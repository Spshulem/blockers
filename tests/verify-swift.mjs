import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createServer } from '../backend/server.mjs';
import { macLAN } from '../backend/lan.mjs';

const exerciseLAN = process.argv.includes('--lan');
const directory = exerciseLAN ? await mkdtemp(join(tmpdir(), 'blocker-swift-lan-')) : undefined;
const lan = directory ? macLAN(directory) : undefined;
if (exerciseLAN && !lan) throw new Error('Run --lan on a Mac connected to a private network.');
const server = createServer({ lan });
server.listen(0, '127.0.0.1');
await once(server, 'listening');
try {
  const path = fileURLToPath(new URL('../client/BlockerApp', import.meta.url));
  const swift = spawn('swift', ['test', '--package-path', path], {
    stdio: 'inherit',
    env: { ...process.env, BLOCKER_TEST_URL: 'http://127.0.0.1:' + server.address().port,
      ...(exerciseLAN ? { BLOCKER_TEST_LAN: '1' } : {}) },
  });
  const [code] = await once(swift, 'exit');
  process.exitCode = code ?? 1;
} finally {
  await new Promise((resolve) => {
    server.close(resolve);
    server.closeAllConnections();
  });
  if (directory) await rm(directory, { recursive: true, force: true });
}
