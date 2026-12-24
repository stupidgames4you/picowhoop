// A deliberately small static server for the release preview. Keeping it here
// means a successful build can be served without Flutter's Chrome runner, which
// sometimes leaves a blank canvas after a release compile on Windows.
const http = require('http');
const fs = require('fs');
const path = require('path');

const root = path.resolve(process.argv[2] || '.');
const port = Number(process.argv[3] || 65429);
const types = {
  '.css': 'text/css',
  '.html': 'text/html',
  '.js': 'text/javascript',
  '.json': 'application/json',
  '.png': 'image/png',
  '.svg': 'image/svg+xml',
  '.wasm': 'application/wasm',
  '.woff2': 'font/woff2',
};

http.createServer((request, response) => {
  let requestPath = decodeURIComponent((request.url || '/').split('?')[0]);
  if (requestPath === '/') requestPath = '/index.html';
  const file = path.resolve(root, `.${requestPath}`);
  if (!file.startsWith(root)) {
    response.writeHead(403);
    response.end();
    return;
  }
  fs.readFile(file, (error, bytes) => {
    if (error) {
      response.writeHead(404);
      response.end('Not found');
      return;
    }
    // The local preview may be offline. Flutter's generated bootstrap otherwise
    // prefers a CDN CanvasKit even though the build carries a local copy, which
    // can leave a release preview as a permanently blank canvas.
    if (path.basename(file) === 'flutter_bootstrap.js') {
      bytes = Buffer.from(bytes.toString().replace(
        '_flutter.buildConfig = {',
        '_flutter.buildConfig = {"useLocalCanvasKit":true,',
      ));
    }
    // Discard Flutter's obsolete asset cache before loading a new preview. This
    // leaves IndexedDB alone, so the app database and its stored band data stay
    // at this origin while an old JavaScript bundle cannot mask a fresh build.
    if (path.basename(file) === 'index.html') {
      bytes = Buffer.from(bytes.toString().replace(
        '<script src="flutter_bootstrap.js" async></script>',
        '<script>navigator.serviceWorker?.getRegistrations().then((rs)=>Promise.all(rs.map((r)=>r.unregister()))).finally(()=>{const s=document.createElement("script");s.src="flutter_bootstrap.js";s.async=true;document.body.appendChild(s);});</script>',
      ));
    }
    response.writeHead(200, {
      'Cache-Control': 'no-store',
      'Content-Type': types[path.extname(file)] || 'application/octet-stream',
    });
    response.end(bytes);
  });
}).listen(port, '127.0.0.1');
