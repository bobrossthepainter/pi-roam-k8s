import { spawn } from 'node:child_process';
import { mkdirSync } from 'node:fs';
import { connect, createServer } from 'node:net';

// The volume is mounted at /home. Let the non-root user own its private subtree.
process.umask(0o077);
mkdirSync(process.env.HOME, { recursive: true, mode: 0o700 });
process.chdir(process.env.HOME);

// Upstream binds only to 127.0.0.1. Forward bytes without rewriting Host,
// Origin, WebSocket upgrades or auth headers. TLS belongs at the private gateway.
const relay = createServer((client) => {
  const upstream = connect(8799, '127.0.0.1');
  client.on('error', () => client.destroy());
  upstream.on('error', () => upstream.destroy());
  client.on('close', () => upstream.destroy());
  upstream.on('close', () => client.destroy());
  client.pipe(upstream).pipe(client);
});
relay.listen(8080, '0.0.0.0', () => {
  // Foreground mode prints a one-time owner credential on stdout. Keep errors,
  // but require an explicit `exec pi-roam` to obtain a link, never log it.
  const server = spawn('pi-roam', ['server', '--port', '8799'], {
    stdio: ['ignore', 'ignore', 'inherit'],
  });
  for (const signal of ['SIGINT', 'SIGTERM']) {
    process.on(signal, () => {
      relay.close();
      server.kill(signal);
    });
  }
  server.once('exit', (code) => process.exit(code ?? 1));
});
