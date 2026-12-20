// Serve the compiled Flutter app only, on this computer only.
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const { exec } = require('node:child_process');
const root = path.resolve(__dirname, '../build/web');
const host = '127.0.0.1';
const port = 55540;
const origin = 'http://' + host + ':' + port;
const open = process.argv.includes('--open');
const types = {
  '.xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  '.html': 'text/html; charset=utf-8', '.css': 'text/css; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8', '.mjs': 'text/javascript; charset=utf-8',
  '.wasm': 'application/wasm', '.json': 'application/json',
  '.webmanifest': 'application/manifest+json', '.svg': 'image/svg+xml',
  '.webp': 'image/webp', '.png': 'image/png', '.ico': 'image/x-icon', '.jpg': 'image/jpeg',
  '.ttf': 'font/ttf', '.otf': 'font/otf', '.woff2': 'font/woff2', '.txt': 'text/plain'
};
const files = new Map();
function index(dir) {
  for (const entry of fs.readdirSync(dir, {withFileTypes: true})) {
    const file = path.join(dir, entry.name);
    if (entry.isDirectory()) index(file);
    if (entry.isFile()) {
      const key = '/' + path.relative(root, file).split(path.sep).join('/');
      files.set(key, file);
      if (entry.name === 'index.html') files.set(key.slice(0, -10), file);
    }
  }
}
if (!fs.existsSync(path.join(root, 'main.dart.js'))) {
  console.error('AgroNova needs a Flutter web build in ' + root);
  process.exit(1);
}
index(root);
const server = http.createServer((req, res) => {
  if (req.headers.host !== host + ':' + port && req.headers.host !== 'localhost:' + port) {
    return res.writeHead(400).end();
  }
  if (!['GET', 'HEAD'].includes(req.method)) return res.writeHead(405).end();
  let key;
  try { key = decodeURIComponent(new URL(req.url, origin).pathname); }
  catch { return res.writeHead(400).end(); }
  if (key === '/kiosk') return res.writeHead(302, {Location: '/kiosk/'}).end();
  if (key === '/download/windows' || key === '/download/windows/') key = '/download/windows.html';
  const file = files.get(key);
  if (!file) return res.writeHead(404).end();
  res.setHeader('Content-Type', types[path.extname(file)] || 'application/octet-stream');
  res.setHeader('Cache-Control', 'no-cache');
  res.setHeader('X-AgroNova-Local', '1');
  if (req.method === 'HEAD') return res.end();
  const input = fs.createReadStream(file);
  input.on('error', () => res.destroy());
  res.on('close', () => input.destroy());
  input.pipe(res);
});
function showApp() {
  console.log('AgroNova is available at ' + origin + '/');
  if (open) exec('start "" "' + origin + '/"', {windowsHide: true});
}
server.on('error', async err => {
  if (err.code === 'EADDRINUSE') {
    try {
      const check = await fetch(origin, {method: 'HEAD', redirect: 'error', signal: AbortSignal.timeout(2000)});
      if (check.headers.get('X-AgroNova-Local') === '1') return showApp();
    } catch {}
  }
  console.error('Could not start AgroNova:', err.message);
  process.exitCode = 1;
});
server.listen(port, host, () => {
  showApp();
  console.log('Keep this window open while working. Press Ctrl+C here to stop the server.');
});
