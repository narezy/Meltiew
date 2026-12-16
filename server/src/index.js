import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { fileURLToPath } from 'node:url';
import { WebSocketServer } from 'ws';
import { openDb } from './db.js';
import { createApi, clientIp } from './api.js';
import { pickLang, msg } from './i18n.js';
import { LANGUAGE_CODES } from './languages.js';
import { PlaceStore } from './studio/places.js';
import { GameHub } from './game.js';
import { OLD_APP_BUFFER } from './outbox.js';
import { createDataStore } from './studio/datastore.js';

const here = path.dirname(fileURLToPath(import.meta.url));
const PORT = Number(process.env.PORT || 7350);
const HOST = process.env.HOST || '127.0.0.1';
const DB_FILE = process.env.MELTIEW_DB || path.join(here, '..', 'data', 'meltiew.db');
const PUBLIC_DIR = process.env.MELTIEW_PUBLIC || path.join(here, '..', 'public');

const log = (...a) => console.log(new Date().toISOString(), ...a);

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.ico': 'image/x-icon',
  '.apk': 'application/vnd.android.package-archive',
  '.json': 'application/json',
  '.glb': 'model/gltf-binary',
  '.wasm': 'application/wasm',
  '.md': 'text/markdown; charset=utf-8',
};

function serveStatic(req, res) {
  const url = new URL(req.url, 'http://local');
  let rel = decodeURIComponent(url.pathname);
  if (rel.endsWith('/')) rel += 'index.html';
  const file = path.normalize(path.join(PUBLIC_DIR, rel));
  if (!file.startsWith(path.normalize(PUBLIC_DIR))) {
    res.writeHead(403).end();
    return;
  }
  fs.stat(file, (err, st) => {
    if (err || !st.isFile()) {
      // Single-page site: extensionless paths (/play, /u/name) get the app shell.
      if (!path.extname(rel)) {
        const shell = path.join(PUBLIC_DIR, 'index.html');
        res.writeHead(200, { 'content-type': MIME['.html'], 'cache-control': 'no-cache' });
        fs.createReadStream(shell).pipe(res);
        return;
      }
      res.writeHead(404, { 'content-type': 'text/plain; charset=utf-8' }).end('Not found');
      return;
    }
    res.writeHead(200, {
      'content-type': MIME[path.extname(file)] || 'application/octet-stream',
      'content-length': st.size,
      // Site code must never go stale after a deploy; images can be cached briefly.
      'cache-control': ['.html', '.js', '.css', '.md'].includes(path.extname(file)) ? 'no-cache' : 'public, max-age=300',
    });
    fs.createReadStream(file).pipe(res);
  });
}

export function startServer({ port = PORT, host = HOST, dbFile = DB_FILE, renderDir, owner } = {}) {
  const db = openDb(dbFile);
  const renders = renderDir || (dbFile === ':memory:' ? path.join(os.tmpdir(), `meltiew-renders-${process.pid}`) : path.join(path.dirname(dbFile), 'renders'));
  // Studio place files, covers and uploaded images live next to the database.
  const studioDir = dbFile === ':memory:' ? path.join(os.tmpdir(), `meltiew-studio-${process.pid}`) : path.join(path.dirname(dbFile), 'studio');
  const store = new PlaceStore(db, studioDir);
  // Support letters and their attachments (private: never served as media).
  const supportDir = dbFile === ':memory:' ? path.join(os.tmpdir(), `meltiew-support-${process.pid}`) : path.join(path.dirname(dbFile), 'support');
  const placeRow = db.prepare("SELECT * FROM places WHERE id = ? AND kind = 'studio' AND deleted = 0");
  let api;
  let datastore;
  const hub = new GameHub({
    log,
    loadBlocks: (id) => api.blockSet(id),
    loadFriends: (id) => api.friendSet(id),
    onJoin: (game) => api.countVisit(placeRow.get(game)?.parent_id || game),
    onCheat: (user, reason, game) => api.cheatReport(user, reason, game),
    places: {
      row: (id) => placeRow.get(id),
      load: (id) => store.load(id),
      // A sub-place is as open as its game's main place.
      root: (id) => placeRow.get(id)?.parent_id || id,
      canJoin: (user, id) => {
        const row = placeRow.get(id);
        return !!row && store.canSee(row.parent_id ? placeRow.get(row.parent_id) : row, user, api.isFriend);
      },
      visit: (id, userId, admittedAt) => {
        const studioRow = placeRow.get(id);
        const root = studioRow?.parent_id || id;
        const first = store.recordVisit(root, userId);
        if (studioRow) {
          try {
            store.recordVisitReward?.(root, userId, admittedAt);
          } catch (e) {
            log(`visit reward not recorded for ${root}: ${e.message}`);
          }
        }
        return first;
      },
      datastore: (placeId, serverId, op) => datastore.handle(placeId, serverId, op),
      // Players leaving during shutdown may arrive after the database closed.
      playtime: (id, userId, ms) => {
        try {
          store.recordPlaytime(placeRow.get(id)?.parent_id || id, userId, ms);
        } catch {}
      },
    },
  });
  api = createApi({ db, hub, renderDir: renders, store, supportDir, owner });
  datastore = createDataStore(db);
  hub.economy = api.economy;
  hub.badges = api.badges;

  const server = http.createServer((req, res) => {
    if (req.url.startsWith('/api/')) {
      api.handle(req, res);
    } else if (req.method === 'GET' || req.method === 'HEAD') {
      serveStatic(req, res);
    } else {
      res.writeHead(405).end();
    }
  });

  // Room for big studio remote-event arguments (a video's frames, a drawing...).
  const wss = new WebSocketServer({ noServer: true, maxPayload: 8 * 1024 * 1024 });
  const MAX_SOCKETS_PER_IP = 3;
  const ipSockets = new Map(); // address -> its open game sockets
  server.on('upgrade', (req, socket, head) => {
    const url = new URL(req.url, 'http://local');
    if (url.pathname !== '/ws') {
      socket.destroy();
      return;
    }
    const auth = api.ipBanned(clientIp(req)) ? null : api.userForToken(url.searchParams.get('token') || '');
    if (!auth) {
      socket.write('HTTP/1.1 401 Unauthorized\r\n\r\n');
      socket.destroy();
      return;
    }
    wss.handleUpgrade(req, socket, head, (ws) => {
      const lang = LANGUAGE_CODES.has(url.searchParams.get('lang')) ? url.searchParams.get('lang') : pickLang(req);
      if (!api.gate.allows('app', url.searchParams.get('v'))) {
        // Close a moment later: apps read messages only while the socket is open,
        // so an instant close would swallow the "please update" and look like a crash.
        ws.send(JSON.stringify({ t: 'kicked', code: 'update', m: msg('update_required', lang, { v: api.gate.min() }) }));
        setTimeout(() => ws.close(4003, 'update'), 1500).unref?.();
        return;
      }
      // A few people at home share an address; a cheat logging in a crowd of bot
      // accounts from one computer doesn't get past this many at once.
      const ip = clientIp(req);
      const fromIp = ipSockets.get(ip) || new Set();
      const others = [...fromIp].filter((w) => w.userId !== auth.user.id).length;
      if (others >= MAX_SOCKETS_PER_IP && auth.user.role !== 'owner' && !/^(127\.|::1$|::ffff:127\.)/.test(ip)) {
        log(`ws refused ${auth.user.username} from ${ip}: ${others} accounts already on`);
        ws.send(JSON.stringify({ t: 'kicked', code: 'ip_limit', m: msg('ip_limit', lang) }));
        setTimeout(() => ws.close(4004, 'ip_limit'), 1500).unref?.();
        return;
      }
      ws.userId = auth.user.id;
      fromIp.add(ws);
      ipSockets.set(ip, fromIp);
      ws.on('close', () => {
        fromIp.delete(ws);
        if (!fromIp.size && ipSockets.get(ip) === fromIp) ipSockets.delete(ip);
      });
      ws.isAlive = true;
      ws.on('pong', () => (ws.isAlive = true));
      log(`ws open ${auth.user.username} from ${ip}`);
      // Apps from 1.6.2 say how big their receive buffer is; older ones have 256 KB.
      const buffer = Math.min(64 * 1024 * 1024, parseInt(url.searchParams.get('buf'), 10) || OLD_APP_BUFFER);
      hub.attach(ws, auth.user, lang, { luau: url.searchParams.get('luau') === '1', buffer });
    });
  });

  // Drop dead mobile connections so the 10-slot servers don't fill with ghosts.
  const heartbeat = setInterval(() => {
    for (const ws of wss.clients) {
      if (!ws.isAlive) {
        ws.terminate();
        continue;
      }
      ws.isAlive = false;
      ws.ping();
    }
  }, 15_000);
  heartbeat.unref();

  server.listen(port, host, () => log(`Meltiew server on http://${host}:${port}`));

  const close = () =>
    new Promise((resolve) => {
      clearInterval(heartbeat);
      api.economy.stop();
      hub.stop();
      wss.close();
      server.closeAllConnections?.();
      server.close(() => {
        db.close();
        resolve();
      });
    });
  return { server, hub, db, close };
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const app = startServer();
  const shutdown = () => {
    log('shutting down');
    app.close().then(() => process.exit(0));
    setTimeout(() => process.exit(0), 3000).unref();
  };
  process.on('SIGINT', shutdown);
  process.on('SIGTERM', shutdown);
}
