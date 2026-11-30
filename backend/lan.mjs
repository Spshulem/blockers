import { execFileSync } from 'node:child_process';
import { createHash, X509Certificate } from 'node:crypto';
import { mkdtempSync, readFileSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:https';
import { networkInterfaces } from 'node:os';
import { join } from 'node:path';

export const lanPort = 4318;
export const localNamePattern = /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.local$/;

export function privateIPv4(address) {
  const octets = address?.split('.').map(Number);
  return octets?.length === 4 && octets.every((n) => Number.isInteger(n) && n >= 0 && n <= 255)
    && (octets[0] === 10 || (octets[0] === 172 && octets[1] >= 16 && octets[1] <= 31)
      || (octets[0] === 192 && octets[1] === 168));
}

export function macLAN(directory) {
  let name;
  try {
    name = execFileSync('/usr/sbin/scutil', ['--get', 'LocalHostName'], { encoding: 'utf8', timeout: 2000 })
      .trim().toLowerCase() + '.local';
  } catch {
    return undefined;
  }
  if (!localNamePattern.test(name)) return undefined;
  return {
    host: name, directory,
    address() {
      const interfaces = Object.entries(networkInterfaces()).filter(([name]) => /^en\d+$/.test(name));
      const address = interfaces.flatMap(([, addresses]) => addresses)
        .find((item) => item.family === 'IPv4' && !item.internal && privateIPv4(item.address))?.address;
      if (!address) throw new Error('No private LAN address');
      return address;
    },
  };
}

function identity(directory, host) {
  const path = join(directory, 'lan-identity.json');
  try {
    return JSON.parse(readFileSync(path, 'utf8'));
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
  }
  // Use RSA here: macOS 27.3 refused the self-signed EC handshake before it reached the pin check.
  const stage = mkdtempSync(join(directory, '.lan-identity-'));
  try {
    const cert = join(stage, 'cert.pem');
    const key = join(stage, 'key.pem');
    execFileSync(process.platform === 'darwin' ? '/usr/bin/openssl' : 'openssl', [
      'req', '-new', '-x509', '-newkey', 'rsa:2048',
      '-nodes', '-keyout', key, '-out', cert, '-days', '3650', '-subj', '/CN=' + host,
      '-addext', 'subjectAltName=DNS:' + host, '-addext', 'extendedKeyUsage=serverAuth',
      '-addext', 'keyUsage=critical,digitalSignature',
    ], { stdio: 'ignore', timeout: 4000 });
    const result = { key: readFileSync(key, 'utf8'), cert: readFileSync(cert, 'utf8') };
    const staged = join(stage, 'identity.json');
    writeFileSync(staged, JSON.stringify(result), { mode: 0o600, flag: 'wx' });
    renameSync(staged, path);
    return result;
  } finally {
    rmSync(stage, { recursive: true, force: true });
  }
}

export async function openLAN(options, router) {
  if (!localNamePattern.test(options.host)) throw new Error("Invalid local hostname");
  const address = options.address();
  const { key, cert } = identity(options.directory, options.host);
  const fingerprint = createHash('sha256').update(new X509Certificate(cert).raw).digest('base64url');
  const server = createServer({
    key, cert, minVersion: 'TLSv1.2',
    ciphers: 'ECDHE-RSA-AES128-GCM-SHA256:ECDHE-RSA-AES256-GCM-SHA384',
    requestTimeout: 15000, headersTimeout: 10000,
  }, router);
  await new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen({ host: address, port: options.port ?? lanPort, exclusive: true }, resolve);
  });
  return {
    authority: options.host + ':' + server.address().port,
    inviteAddress: options.host + ':' + fingerprint,
    close() {
      server.close();
      server.closeAllConnections();
    },
  };
}
