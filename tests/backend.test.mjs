import assert from 'node:assert/strict';
import { once } from 'node:events';
import { createHash } from 'node:crypto';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import { request } from 'node:http';
import { request as secureRequest } from 'node:https';
import { createServer as reservePort } from 'node:net';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { createServer } from '../backend/server.mjs';

const ts = (value) => Date.parse(value);

async function start(t, options = {}) {
  const server = createServer(options);
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const close = () => new Promise((resolve) => {
    server.close(resolve);
    server.closeAllConnections();
  });
  t.after(close);
  const base = 'http://127.0.0.1:' + server.address().port;
  const call = async (method, path, { token, body, status = 200, headers = {} } = {}) => {
    const bytes = body === undefined ? undefined : JSON.stringify(body);
    const { actual, retryAfter, data } = await new Promise((resolve, reject) => {
      const req = request(base + '/api' + path, { method, headers: {
        ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}),
        ...(token ? { Authorization: 'Bearer ' + token } : {}),
        ...headers,
      } }, async (response) => {
        try {
          let raw = '';
          for await (const chunk of response.setEncoding('utf8')) raw += chunk;
          resolve({ actual: response.statusCode, retryAfter: response.headers['retry-after'], data: JSON.parse(raw) });
        } catch (error) { reject(error); }
      });
      req.on('error', reject);
      req.end(bytes);
    });
    assert.equal(actual, status, JSON.stringify(data));
    if (status === 429) assert.ok(Number(retryAfter) > 0);
    return data;
  };
  const create = (name, zone = 'America/New_York') => call('POST', '/workspaces', {
    body: { workspaceName: name + ' team', displayName: name, timeZone: zone }, status: 201,
  });
  const joinTeam = (displayName, code, status = 201) =>
    call('POST', '/join', { body: { displayName, code }, status });
  const as = ({ token }) => (method, path, options = {}) =>
    call(method, path, { ...options, token });
  return { close, call, create, joinTeam, as };
}

test('local sharing is opt-in, pinned TLS, and limited to one workspace', async (t) => {
  const directory = await mkdtemp(join(tmpdir(), 'blocker-lan-'));
  t.after(() => rm(directory, { force: true, recursive: true }));
  const reservation = reservePort();
  reservation.listen(0, '127.0.0.1');
  await once(reservation, 'listening');
  const port = reservation.address().port;
  await new Promise((resolve) => reservation.close(resolve));
  const host = 'blocker-test.local';
  const { create, as, joinTeam } = await start(t, {
    dataFile: join(directory, 'data.json'),
    lan: { host, directory, port, address: () => '127.0.0.1' },
  });
  const owner = await create('Owner');
  const stranger = await create('Different workspace');
  const member = await joinTeam('Existing member', owner.inviteCode);
  assert.deepEqual((await as(owner)('GET', '/snapshot')).localShare, { address: null });
  await as(member)('POST', '/lan', { body: {}, status: 403 });
  const { address } = await as(owner)('POST', '/lan', { body: {} });
  const [dns, fingerprint] = address.split(':');
  assert.equal(dns, host);
  const { cert } = JSON.parse(await readFile(join(directory, 'lan-identity.json'), 'utf8'));
  const send = (path, { body, token, status = 200, headers, pin = fingerprint } = {}) =>
    new Promise((resolve, reject) => {
      const req = secureRequest({
        hostname: '127.0.0.1', port, servername: host, ca: cert, path: '/api/' + path,
        checkServerIdentity(_, peer) {
          if (createHash('sha256').update(peer.raw).digest('base64url') !== pin) return new Error('Wrong pin');
        },
        method: body ? 'POST' : 'GET',
        headers: {
          Host: host + ':' + port, 'Content-Type': 'application/json',
          ...(token ? { Authorization: 'Bearer ' + token } : {}), ...headers,
        },
      }, async (res) => {
        try {
          const chunks = [];
          for await (const value of res) chunks.push(value);
          assert.equal(res.statusCode, status);
          resolve(JSON.parse(Buffer.concat(chunks).toString('utf8')));
        } catch (error) { reject(error); }
      });
      req.on('error', reject);
      req.end(body ? JSON.stringify(body) : undefined);
    });
  await assert.rejects(send('health', { pin: 'wrong' }), /Wrong pin/);
  await send('workspaces', { body: {}, status: 403 });
  await send('health', { headers: { Origin: 'https://example.test' }, status: 403 });
  await send('snapshot', { token: stranger.token, status: 401 });
  await send('join', { body: { displayName: 'Other', code: stranger.inviteCode }, status: 404 });
  const guest = await send('join', {
    body: { displayName: 'Guest', code: owner.inviteCode }, status: 201,
  });
  assert.equal(guest.workspaceId, owner.workspaceId);
  assert.equal((await send('snapshot', { token: guest.token })).localShare, undefined);
  await send('lan', { token: owner.token, body: {}, status: 403 });
  const item = await as(owner)('POST', '/blockers', {
    body: { recipientId: guest.userId, description: 'Review the LAN test' }, status: 201,
  });
  assert.equal((await send('snapshot', { token: guest.token })).open[0].id, item.id);
  const ack = await send('blockers/' + item.id + '/acknowledge', { token: guest.token, body: {} });
  assert.ok(ack.acknowledgedAt);
  await as(owner)('POST', '/blockers/' + item.id + '/resolve', { body: {} });
  assert.equal((await send('snapshot', { token: guest.token })).open.length, 0);
  await as(owner)('DELETE', '/lan');
  await assert.rejects(send('health'), /ECONNREFUSED|socket hang up/);
});

test('Tailscale guests must use the configured HTTPS proxy and a workspace invite', async (t) => {
  const host = 'desk.tail-example.ts.net';
  const { call, create, as } = await start(t, { tailnetHost: host });
  const owner = await create('Owner');
  const forwarded = { Host: host + ':8443', 'X-Forwarded-Host': host + ':8443', 'X-Forwarded-Proto': 'https' };
  assert.equal((await as(owner)('GET', '/snapshot')).tailnetHost, host);
  await call('GET', '/health', { headers: { Host: host + ':8443' }, status: 403 });
  await call('GET', '/health', { headers: { ...forwarded, 'X-Forwarded-Proto': 'http' }, status: 403 });
  await call('GET', '/health', { headers: { ...forwarded, Host: 'unconfigured.tail-example.ts.net:8443' }, status: 403 });
  await call('GET', '/health', { headers: { ...forwarded, Host: 'localhost:4317' }, status: 403 });
  await call('GET', '/health', { headers: { ...forwarded, Origin: 'https://example.com' }, status: 403 });
  await call('GET', '/health', { headers: { ...forwarded, 'Tailscale-Funnel-Request': '?1' }, status: 403 });
  await call('POST', '/workspaces', { headers: forwarded, body: {}, status: 403 });
  await call('GET', '/health', { headers: forwarded });
  await call('GET', '/snapshot', { headers: forwarded, token: owner.inviteCode, status: 401 });
  await call('POST', '/join', { headers: forwarded, body: { displayName: 'No invite', code: 'invalid' }, status: 404 });
  const guest = await call('POST', '/join', {
    headers: forwarded, body: { displayName: 'Guest', code: owner.inviteCode }, status: 201,
  });
  assert.equal(guest.workspaceId, owner.workspaceId);
  assert.equal((await as(guest)('GET', '/snapshot', { headers: forwarded })).tailnetHost, undefined);
  const request = await as(owner)('POST', '/blockers', {
    body: { recipientId: guest.userId, description: 'Review the beta' }, status: 201,
  });
  assert.equal((await as(guest)('GET', '/snapshot', { headers: forwarded })).open[0].id, request.id);
  await as(guest)('POST', '/blockers/' + request.id + '/acknowledge', { headers: forwarded, body: {} });
  await as(owner)('DELETE', '/invite');
  await call('POST', '/join', {
    headers: forwarded, body: { displayName: 'Late guest', code: owner.inviteCode }, status: 404,
  });
  await as(guest)('GET', '/snapshot', { headers: forwarded });
});

test('distinct HTTP clients share send, poke, acknowledge and resolve; workspace and roles stay isolated', async (t) => {
  let now = ts('2026-11-06T20:00:00Z'); // Friday 15:00 New York
  const { call, create, joinTeam, as } = await start(t, { clock: () => now });
  const alice = await create('Alice');
  const bob = await joinTeam('Bob', alice.inviteCode);
  const carol = await joinTeam('Carol', alice.inviteCode);
  const eve = await create('Eve');
  assert.notEqual(alice.token, bob.token);
  assert.notEqual(alice.userId, bob.userId);
  assert.equal(alice.workspaceId, bob.workspaceId);
  await call('GET', '/snapshot', { token: alice.inviteCode, status: 401 });

  const a = as(alice), b = as(bob), c = as(carol), e = as(eve);
  const roster = await a('GET', '/snapshot');
  assert.deepEqual(roster.members.map(({ name }) => name), ['Alice', 'Bob', 'Carol']);
  assert.equal((await e('GET', '/snapshot')).members.length, 1);
  const description = 'Need the new billing numbers';
  const url = 'https://example.test/tickets/27';
  await e('POST', '/blockers', { body: { recipientId: bob.userId, description }, status: 404 });
  await a('POST', '/blockers', { body: { recipientId: alice.userId, description }, status: 400 });

  const item = await a('POST', '/blockers', {
    body: { recipientId: bob.userId, description, url }, status: 201,
  });
  const path = '/blockers/' + item.id;
  const inbox = await b('GET', '/snapshot');
  assert.deepEqual(inbox.open, [item]);
  assert.equal(inbox.open[0].acknowledgedAt, null);
  assert.equal(inbox.open[0].url, url);
  const team = await c('GET', '/snapshot');
  assert.equal(team.open[0].description, description);
  assert.equal(team.open[0].url, null);
  assert.equal((await e('GET', '/snapshot')).open.length, 0);
  assert.equal((await c('GET', '/report')).sources.length, 0);

  for (const [client, action, status] of [
    [c, '/acknowledge', 404], [e, '/acknowledge', 404], [a, '/acknowledge', 403],
    [b, '/resolve', 403], [b, '/poke', 403], [c, '/poke', 404],
  ]) {
    await client('POST', path + action, { body: {}, status });
  }

  const poked = await a('POST', path + '/poke', { body: {} });
  assert.equal(poked.lastPokedAt, now);
  now += 1_000;
  await a('POST', path + '/poke', { body: {}, status: 429 });
  now += 15 * 60_000;
  await a('POST', path + '/poke', { body: {} });
  assert.equal((await b('GET', '/snapshot')).open[0].lastPokedAt, now);

  now = ts('2026-11-06T20:45:00Z');
  await b('POST', path + '/acknowledge', { body: {} });
  const acknowledgedAt = now;
  now += 2_000;
  await b('POST', path + '/acknowledge', { body: {} });
  assert.equal((await a('GET', '/snapshot')).open[0].acknowledgedAt, acknowledgedAt);

  now = ts('2026-11-09T16:00:00Z'); // Monday 11:00 New York
  await a('POST', path + '/resolve', { body: {} });
  const resolvedAt = now;
  now += 1_000;
  await a('POST', path + '/resolve', { body: {} });
  await a('POST', path + '/poke', { body: {}, status: 409 });
  for (const client of [a, b]) {
    const state = await client('GET', '/snapshot');
    assert.equal(state.open.length, 0);
    assert.equal(state.recentResolved[0].resolvedAt, resolvedAt);
  }
  assert.equal((await c('GET', '/snapshot')).recentResolved.length, 0);

  for (const [client, outbound] of [[a, true], [b, false]]) {
    const { sources, totals } = await client('GET', '/report');
    assert.equal(sources.length, 1);
    assert.equal(sources[0].blocker.id, item.id);
    assert.equal(sources[0].ackSeconds, 45 * 60);
    assert.equal(sources[0].waitingSeconds, 4 * 3600);
    assert.equal(totals.waitingOnOthersSeconds, outbound ? 4 * 3600 : 0);
    assert.equal(totals.othersWaitedOnYouSeconds, outbound ? 0 : 4 * 3600);
    assert.equal(totals[outbound ? 'sentAckSeconds' : 'receivedAckSeconds'], 45 * 60);
  }
});

test('owner can rotate and revoke invites; expiry and duplicate names do not authenticate', async (t) => {
  let now = ts('2026-11-02T00:00:00Z');
  const { create, joinTeam, as } = await start(t, { clock: () => now });
  const alice = await create('Alice');
  const bob = await joinTeam('Bob', alice.inviteCode);
  await joinTeam(' ALICE ', alice.inviteCode, 409);
  await as(bob)('POST', '/invite', { body: {}, status: 403 });
  await as(bob)('DELETE', '/invite', { status: 403 });
  const fresh = await as(alice)('POST', '/invite', { body: {} });
  assert.notEqual(fresh.code, alice.inviteCode);
  await joinTeam('Charlie', alice.inviteCode, 404);
  await as(alice)('DELETE', '/invite');
  await joinTeam('Charlie', fresh.code, 404);
  const expiring = await as(alice)('POST', '/invite', { body: {} });
  now = expiring.expiresAt;
  await joinTeam('Charlie', expiring.code, 404);
  assert.equal((await as(bob)('GET', '/snapshot')).viewerId, bob.userId);
});

test('blocks unsafe links and browser requests; caps failed invite attempts and authenticated writes', async (t) => {
  const { call, create, joinTeam, as } = await start(t);
  const alice = await create('Alice');
  const bob = await joinTeam('Bob', alice.inviteCode);
  const bad = [
    'javascript:alert(1)', 'file:///tmp/blocker', 'https://user@host.test',
    'https://host.test/a\nb', 'https://host.test/%0d%0a', 'https://host.test\\attacker.test',
    '//host.test', 'https://host.test/' + 'a'.repeat(2048),
  ];
  for (const url of bad) {
    await as(alice)('POST', '/blockers', {
      body: { recipientId: bob.userId, description: 'test', url }, status: 400,
    });
  }
  await as(alice)('POST', '/blockers', {
    body: { recipientId: bob.userId, description: 'a'.repeat(10000) }, status: 413,
  });
  await call('POST', '/join', {
    body: { code: alice.inviteCode, displayName: 'Web' },
    headers: { Origin: 'https://example.test' }, status: 403,
  });
  for (let i = 0; i < 23; i++) {
    await joinTeam('Guess', 'A'.repeat(22), 404);
  }
  await joinTeam('Guess', 'A'.repeat(22), 429);
  for (let i = bad.length + 1; i < 30; i++) {
    await as(alice)('POST', '/blockers', {
      body: { recipientId: bob.userId, description: '' }, status: 400,
    });
  }
  await as(alice)('POST', '/blockers', {
    body: { recipientId: bob.userId, description: 'test' }, status: 429,
  });
});

test('rolling report clips waiting independently of acknowledgement and crosses a DST weekend', async (t) => {
  let now = ts('2026-03-06T21:00:00Z'); // Friday 16:00 EST
  const { create, joinTeam, as } = await start(t, { clock: () => now });
  const alice = await create('Alice');
  const bob = await joinTeam('Bob', alice.inviteCode);
  const item = await as(alice)('POST', '/blockers', {
    body: { recipientId: bob.userId, description: 'Waiting across daylight savings' }, status: 201,
  });
  now = ts('2026-03-09T14:00:00Z'); // Monday 10:00 EDT
  let report = await as(bob)('GET', '/report');
  assert.equal(report.sources[0].waitingSeconds, 7200);
  assert.equal(report.sources[0].ackSeconds, null);
  await as(alice)('POST', '/blockers/' + item.id + '/resolve', { body: {} });
  await as(bob)('POST', '/blockers/' + item.id + '/acknowledge', { body: {}, status: 409 });

  now = ts('2026-03-13T22:00:00Z'); // Window starts after Friday work ends
  report = await as(bob)('GET', '/report');
  assert.equal(report.sources[0].waitingSeconds, 3600);
  assert.equal(report.totals.receivedAckSeconds, null);
});

test('optional local storage restores identity, requests, and revocation across an HTTP server restart', async (t) => {
  const dir = await mkdtemp(join(tmpdir(), 'blocker-tests-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const dataFile = join(dir, 'state.json');
  const first = await start(t, { dataFile });
  const alice = await first.create('Alice');
  const bob = await first.joinTeam('Bob', alice.inviteCode);
  const item = await first.as(alice)('POST', '/blockers', {
    body: { recipientId: bob.userId, description: 'Persistent question' }, status: 201,
  });
  await first.as(alice)('DELETE', '/invite');
  await first.close();
  const second = await start(t, { dataFile });
  assert.equal((await second.as(bob)('GET', '/snapshot')).open[0].id, item.id);
  await second.joinTeam('Charlie', alice.inviteCode, 404);
});
