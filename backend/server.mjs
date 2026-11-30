import { createHash, randomBytes, randomUUID } from 'node:crypto';
import { readFileSync, realpathSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { createServer as httpServer } from 'node:http';
import { pathToFileURL } from 'node:url';
import { weeklyReport } from './report.mjs';
import { macLAN, openLAN, privateIPv4 } from './lan.mjs';

const MINUTE = 60_000;
const INVITE_LIFETIME = 24 * 60 * MINUTE;
const POKE_COOLDOWN = 15 * MINUTE;
const MAX_BODY = 8192;
const tokenPattern = /^[a-zA-Z0-9_-]{43}$/;
const codePattern = /^[a-zA-Z0-9_-]{22}$/;
const tailnetHostPattern = /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.ts\.net$/;
const tailnetPort = 8443;
const idPattern = /^[0-9a-f-]{36}$/;
const digest = (secret) => createHash('sha256').update(secret).digest('hex');
const secret = (size) => randomBytes(size).toString('base64url');

class Fault extends Error {
  constructor(status, message, retryAfter) {
    super(message);
    this.status = status;
    this.retryAfter = retryAfter;
  }
}
function fail(status, message, retryAfter) {
  throw new Fault(status, message, retryAfter);
}

function load(file) {
  if (file) {
    try {
      const state = JSON.parse(readFileSync(file, 'utf8'));
      if (state.version !== 1 || !Array.isArray(state.workspaces)) throw new Error('Invalid Blocker data file.');
      return state;
    } catch (error) {
      if (error.code !== 'ENOENT') throw error;
    }
  }
  return { version: 1, workspaces: [] };
}

function save(file, state) {
  if (!file) return;
  const temporary = file + '.' + randomUUID() + '.tmp';
  try {
    writeFileSync(temporary, JSON.stringify(state), { flag: 'wx', mode: 0o600 });
    renameSync(temporary, file);
  } finally {
    rmSync(temporary, { force: true });
  }
}

function limiter() {
  const entries = new Map();
  let sweepAt = -Infinity;
  return (key, max, window, now) => {
    if (now >= sweepAt) {
      for (const [key, entry] of entries) {
        if (entry.until <= now) entries.delete(key);
      }
      sweepAt = now + MINUTE;
    }
    let entry = entries.get(key);
    if (!entry || entry.until <= now) {
      entry = { count: 0, until: now + window };
      entries.set(key, entry);
    }
    if (entry.count >= max) fail(429, 'Too many attempts. Try again later.', Math.ceil((entry.until - now) / 1000));
    entry.count++;
  };
}

function reply(res, status, data, extra = {}) {
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff', ...extra,
  });
  res.end(JSON.stringify(data));
}

async function readBody(req) {
  if (req.headers['content-type']?.split(';')[0].trim().toLowerCase() !== 'application/json') {
    fail(415, 'Use application/json.');
  }
  if (Number(req.headers['content-length']) > MAX_BODY) fail(413, 'Request body is too large.');
  const chunks = [];
  let length = 0;
  for await (const chunk of req.iterator({ destroyOnReturn: false })) {
    length += chunk.length;
    if (length > MAX_BODY) fail(413, 'Request body is too large.');
    chunks.push(chunk);
  }
  let body;
  try {
    body = JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(Buffer.concat(chunks)));
  } catch {
    fail(400, 'Invalid JSON.');
  }
  if (!body || typeof body !== 'object' || Array.isArray(body)) fail(400, 'Expected a JSON object.');
  return body;
}

function requiredText(value, max, label) {
  if (typeof value !== 'string' || /[\p{Cc}\p{Cf}]/u.test(value)) fail(400, label + ' must be plain text.');
  const trimmed = value.trim().normalize('NFC');
  if (!trimmed || [...trimmed].length > max) fail(400, label + ' must be 1–' + max + ' characters.');
  return trimmed;
}

function optionalLink(value) {
  if (value == null || value === '') return null;
  if (typeof value !== 'string' || value.length > 2048 || /[\s\\\p{Cc}\p{Cf}]|%(?:0[0-9a-f]|1[0-9a-f]|7f)/iu.test(value)) {
    fail(400, 'Enter a valid HTTP or HTTPS link.');
  }
  const authority = value.match(/^https?:\/\/([^/?#]+)/i)?.[1];
  if (!authority || authority.includes('@')) fail(400, 'Use an HTTP or HTTPS link without credentials.');
  let url;
  try {
    url = new URL(value);
  } catch {
    fail(400, 'Enter a valid HTTP or HTTPS link.');
  }
  if (url.username || url.password || !url.hostname || url.href.length > 2048) fail(400, 'Enter a valid HTTP or HTTPS link.');
  return url.href;
}

function timeZone(value) {
  if (typeof value !== 'string' || value.length > 80 || !/^[a-zA-Z_][a-zA-Z0-9_+/-]*$/.test(value)) {
    fail(400, 'Use an IANA time zone, such as America/New_York.');
  }
  try {
    return new Intl.DateTimeFormat('en', { timeZone: value }).resolvedOptions().timeZone;
  } catch {
    fail(400, 'Unknown time zone.');
  }
}

function newInvite(workspace, now) {
  const code = secret(16);
  const expiresAt = now + INVITE_LIFETIME;
  workspace.invite = { hash: digest(code), expiresAt };
  return { code, expiresAt };
}

function addMember(workspace, displayName) {
  const name = requiredText(displayName, 40, 'Display name');
  if (workspace.members.some((member) => member.name.toLowerCase() === name.toLowerCase())) {
    fail(409, 'That display name is already in use.');
  }
  if (workspace.members.length >= 50) fail(409, 'This workspace has reached its member limit.');
  const token = secret(32);
  const userId = randomUUID();
  workspace.members.push({ id: userId, name, tokenHash: digest(token) });
  return { token, userId, workspaceId: workspace.id };
}

const participant = (blocker, userId) => blocker.requesterId === userId || blocker.recipientId === userId;

function snapshot(workspace, userId, now, tailnetHost, localShare) {
  const owner = workspace.ownerId === userId;
  const ordered = workspace.blockers.toReversed();
  return {
    viewerId: userId, workspaceId: workspace.id, workspaceName: workspace.name, timeZone: workspace.timeZone,
    isOwner: owner,
    inviteExpiresAt: owner && workspace.invite?.expiresAt > now ? workspace.invite.expiresAt : null,
    ...(owner && tailnetHost ? { tailnetHost } : {}),
    ...(owner && localShare ? { localShare } : {}),
    members: workspace.members.map(({ id, name }) => ({ id, name })),
    open: ordered.filter((item) => item.resolvedAt === null).map((item) => participant(item, userId)
      ? item : { ...item, url: null, lastPokedAt: null }),
    recentResolved: ordered.filter((item) => item.resolvedAt !== null && participant(item, userId))
      .sort((a, b) => b.resolvedAt - a.resolvedAt).slice(0, 20),
  };
}

export function createServer({ dataFile, clock = Date.now, tailnetHost, lan } = {}) {
  if (tailnetHost !== undefined && !tailnetHostPattern.test(tailnetHost)) {
    throw new Error('BLOCKER_TAILNET_HOST must be a lowercase Tailscale Serve DNS name without a port.');
  }
  const tailnetAuthority = tailnetHost && tailnetHost + ':' + tailnetPort;
  let state = load(dataFile);
  const limit = limiter();
  let lanListener;
  let openingLAN;

  function startSharing() {
    if (!openingLAN) {
      openingLAN = openLAN(lan, (req, res) => route(req, res, true))
        .then((listener) => { lanListener = listener; return listener; })
        .finally(() => { openingLAN = undefined; });
    }
    return openingLAN;
  }

  function authenticate(req) {
    const token = req.headers.authorization?.match(/^Bearer (.+)$/)?.[1];
    if (token && tokenPattern.test(token)) {
      const hash = digest(token);
      for (const workspace of state.workspaces) {
        const member = workspace.members.find(({ tokenHash }) => tokenHash === hash);
        if (member) return { workspaceId: workspace.id, userId: member.id };
      }
    }
    fail(401, 'A valid Blocker session is required.');
  }

  function mutate(change) {
    const draft = structuredClone(state);
    const result = change(draft);
    save(dataFile, draft);
    state = draft;
    return result;
  }

  async function route(req, res, fromLAN = false) {
    try {
      const host = req.headers.host?.toLowerCase();
      const proxied = !fromLAN && tailnetAuthority && host === tailnetAuthority
        && req.headers['x-forwarded-host']?.toLowerCase() === tailnetAuthority
        && req.headers['x-forwarded-proto'] === 'https';
      const local = !fromLAN && /^(?:localhost|127\.0\.0\.1)(?::[0-9]{1,5})?$/i.test(host ?? '')
        && req.headers['x-forwarded-host'] === undefined && req.headers['x-forwarded-proto'] === undefined;
      const shared = fromLAN && lanListener && state.lanWorkspaceId
        && req.socket.encrypted && host === lanListener.authority
        && (privateIPv4(req.socket.remoteAddress) || (req.socket.localAddress === '127.0.0.1' && req.socket.remoteAddress === '127.0.0.1'))
        && req.headers['x-forwarded-host'] === undefined && req.headers['x-forwarded-proto'] === undefined;
      if ((!local && !proxied && !shared) || req.headers.origin !== undefined || req.headers['tailscale-funnel-request'] !== undefined) {
        fail(403, 'Use the address in the Blocker invite code.');
      }
      const path = req.url;
      const method = req.method;
      const now = clock();
      const ip = req.socket.remoteAddress;
      if (method === 'GET' && path === '/api/health') return reply(res, 200, { ok: true });

      if (method === 'POST' && path === '/api/workspaces') {
        if (!local) fail(403, 'Create workspaces on the host Mac.');
        limit('create:' + ip, 8, 10 * MINUTE, now);
        const body = await readBody(req);
        const result = mutate((draft) => {
          if (draft.workspaces.length >= 100) fail(409, 'This server has reached its workspace limit.');
          const workspace = {
            id: randomUUID(), name: requiredText(body.workspaceName, 60, 'Workspace name'),
            timeZone: timeZone(body.timeZone), members: [], blockers: [],
          };
          const session = addMember(workspace, body.displayName);
          workspace.ownerId = session.userId;
          const invite = newInvite(workspace, now);
          draft.workspaces.push(workspace);
          return { ...session, inviteCode: invite.code };
        });
        return reply(res, 201, result);
      }

      if (method === 'POST' && path === '/api/join') {
        limit('join:' + ip, 24, 10 * MINUTE, now);
        const body = await readBody(req);
        const code = typeof body.code === 'string' ? body.code.trim() : '';
        if (!codePattern.test(code)) fail(404, 'Invalid or expired pairing code.');
        const hash = digest(code);
        const session = mutate((draft) => {
          const workspace = draft.workspaces.find((item) => item.invite?.hash === hash && item.invite.expiresAt > now);
          if (!workspace || (fromLAN && workspace.id !== draft.lanWorkspaceId)) fail(404, 'Invalid or expired pairing code.');
          return addMember(workspace, body.displayName);
        });
        return reply(res, 201, session);
      }

      limit('api:' + ip, 2400, MINUTE, now);
      const { userId, workspaceId } = authenticate(req);
      if (fromLAN && workspaceId !== state.lanWorkspaceId) fail(401, 'A valid Blocker session is required.');
      const localShare = local && lan ? {
        address: state.lanWorkspaceId === workspaceId ? lanListener?.inviteAddress ?? null : null,
      } : undefined;
      if (method === 'GET') {
        limit('read:' + userId, 120, MINUTE, now);
        const workspace = state.workspaces.find(({ id }) => id === workspaceId);
        if (path === '/api/snapshot') return reply(res, 200, snapshot(workspace, userId, now, tailnetHost, localShare));
        if (path === '/api/report') return reply(res, 200, weeklyReport(workspace, userId, now));
        fail(404, 'Unknown endpoint.');
      }

      limit('write:' + userId, 30, MINUTE, now);
      const body = method === 'POST' ? await readBody(req) : {};
      if (path === '/api/lan' && (method === 'POST' || method === 'DELETE')) {
        if (!local || !lan || state.workspaces.find(({ id }) => id === workspaceId).ownerId !== userId) {
          fail(403, 'Only the owner can share from the host Mac.');
        }
        if (state.lanWorkspaceId && state.lanWorkspaceId !== workspaceId) fail(409, 'This Mac is sharing another workspace.');
        if (openingLAN) fail(409, 'Blocker is already starting local sharing. Try again in a moment.');
        if (method === 'DELETE') {
          mutate((draft) => { delete draft.lanWorkspaceId; });
          lanListener?.close();
          lanListener = undefined;
          return reply(res, 200, { address: null });
        }
        if (!lanListener) {
          try { await startSharing(); }
          catch { fail(503, 'Couldn’t share on this network. Connect to the same Wi-Fi as your teammate and try again.'); }
        }
        try {
          mutate((draft) => { draft.lanWorkspaceId = workspaceId; });
        } catch (error) {
          lanListener.close();
          lanListener = undefined;
          throw error;
        }
        return reply(res, 200, { address: lanListener.inviteAddress });
      }
      const result = mutate((draft) => {
        if (fromLAN && workspaceId !== draft.lanWorkspaceId) fail(401, 'A valid Blocker session is required.');
        const workspace = draft.workspaces.find(({ id }) => id === workspaceId);
        if (path === '/api/invite') {
          if (workspace.ownerId !== userId) fail(403, 'Only the workspace owner can manage pairing codes.');
          if (method === 'POST') return newInvite(workspace, now);
          if (method === 'DELETE') {
            workspace.invite = null;
            return { ok: true };
          }
        }
        if (method === 'POST' && path === '/api/blockers') {
          if (body.recipientId === userId) fail(400, 'Choose a teammate.');
          if (!workspace.members.some(({ id }) => id === body.recipientId)) fail(404, 'Teammate not found.');
          if (workspace.blockers.length >= 5000
              || workspace.blockers.filter((item) => item.requesterId === userId && item.resolvedAt === null).length >= 50) {
            fail(409, 'Request limit reached.');
          }
          const blocker = {
            id: randomUUID(), requesterId: userId, recipientId: body.recipientId,
            description: requiredText(body.description, 240, 'Description'), url: optionalLink(body.url),
            createdAt: now, acknowledgedAt: null, resolvedAt: null, lastPokedAt: null,
          };
          workspace.blockers.push(blocker);
          return blocker;
        }

        const match = method === 'POST' && path?.match(/^\/api\/blockers\/([^/]+)\/(acknowledge|resolve|poke)$/);
        if (!match || !idPattern.test(match[1])) fail(404, 'Unknown endpoint.');
        const [, id, action] = match;
        const blocker = workspace.blockers.find((item) => item.id === id && participant(item, userId));
        if (!blocker) fail(404, 'Request not found.');
        if (action === 'acknowledge') {
          if (blocker.recipientId !== userId) fail(403, 'Only the recipient can acknowledge.');
          if (blocker.acknowledgedAt !== null) return blocker;
          if (blocker.resolvedAt !== null) fail(409, 'This request is already resolved.');
          blocker.acknowledgedAt = now;
        } else {
          if (blocker.requesterId !== userId) fail(403, 'Only the requester can resolve or poke.');
          if (action === 'resolve') blocker.resolvedAt ??= now;
          else {
            if (blocker.resolvedAt !== null) fail(409, 'This request is already resolved.');
            const elapsed = now - (blocker.lastPokedAt ?? -Infinity);
            if (elapsed < POKE_COOLDOWN) {
              fail(429, 'Wait 15 minutes between pokes.', Math.ceil((POKE_COOLDOWN - elapsed) / 1000));
            }
            blocker.lastPokedAt = now;
          }
        }
        return blocker;
      });
      return reply(res, path === '/api/blockers' ? 201 : 200, result);
    } catch (error) {
      req.resume();
      if (!res.destroyed) {
        if (error instanceof Fault) {
          reply(res, error.status, { error: error.message }, error.retryAfter ? { 'Retry-After': error.retryAfter } : {});
        } else {
          console.error('Blocker could not complete an HTTP request:', error.code ?? error.name);
          reply(res, 500, { error: 'The local server could not complete this request.' });
        }
      }
    }
  }
  const server = httpServer({ requestTimeout: 15_000, headersTimeout: 10_000 }, (req, res) => route(req, res));
  server.once('listening', () => {
    if (lan && state.lanWorkspaceId) startSharing().catch(() => {
      console.error('Blocker could not restore local sharing.');
    });
  });
  server.once('close', () => { lanListener?.close(); });
  return server;
}

function invokedDirectly() {
  try { return import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href; }
  catch { return false; }
}

if (invokedDirectly()) {
  const port = Number(process.env.BLOCKER_PORT ?? 4317);
  if (!Number.isInteger(port) || port < 1 || port > 65535) throw new Error('Invalid BLOCKER_PORT.');
  const dataFile = process.env.BLOCKER_DATA_FILE;
  const directory = process.env.BLOCKER_MANAGED_DIRECTORY;
  const parent = Number(process.env.BLOCKER_PARENT_PID);
  if (Number.isSafeInteger(parent) && parent > 1) {
    setInterval(() => { if (process.ppid !== parent) process.exit(0); }, 2000).unref();
  }
  createServer({ dataFile, tailnetHost: process.env.BLOCKER_TAILNET_HOST, lan: directory && macLAN(directory) })
    .listen(port, '127.0.0.1', () => {
      console.log('Blocker is listening at http://localhost:' + port);
    });
}
