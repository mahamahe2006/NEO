'use strict';

const { spawn } = require('node:child_process');
const path = require('node:path');

const host = process.env.HOST || '0.0.0.0';
const port = process.env.PORT || '5000';
const publicDir = path.join(__dirname, 'public');

console.log(`Starting NEO AI PHP backend on http://${host}:${port} ...`);

const phpServer = spawn('php', ['-S', `${host}:${port}`, '-t', publicDir], {
  cwd: __dirname,
  stdio: 'inherit',
  windowsHide: false,
});

phpServer.on('error', (err) => {
  if (err && err.code === 'ENOENT') {
    console.error(
      'PHP CLI ("php") was not found in PATH. Install PHP 8.2+ or add it to PATH.',
    );
  } else {
    console.error('Failed to start PHP backend:', err.message);
  }
  process.exit(1);
});

for (const signal of ['SIGINT', 'SIGTERM']) {
  process.on(signal, () => {
    if (!phpServer.killed) {
      phpServer.kill(signal);
    }
  });
}

phpServer.on('exit', (code) => {
  process.exit(code ?? 0);
});
