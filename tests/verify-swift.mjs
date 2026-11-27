import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { fileURLToPath } from 'node:url';
import { createServer } from '../backend/server.mjs';

const server = createServer();
server.listen(0, '127.0.0.1');
await once(server, 'listening');
try {
  const path = fileURLToPath(new URL('../client/BlockerApp', import.meta.url));
  const swift = spawn('swift', ['test', '--package-path', path], {
    stdio: 'inherit',
    env: { ...process.env, BLOCKER_TEST_URL: 'http://127.0.0.1:' + server.address().port },
  });
  const [code] = await once(swift, 'exit');
  process.exitCode = code ?? 1;
} finally {
  await new Promise((resolve) => {
    server.close(resolve);
    server.closeAllConnections();
  });
}
