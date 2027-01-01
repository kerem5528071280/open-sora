#!/usr/bin/env node
/**
 * OpenSora sync server — zero-dependency Node.js (>=22.5).
 *
 * Provides email/password accounts, QR/code based device pairing, and
 * last-write-wins library sync backed by SQLite (node:sqlite).
 *
 * Run:
 *   PORT=8787 HOST=0.0.0.0 DATA_FILE=./data/opensora.sqlite node server/server.mjs
 */
import http from 'node:http';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { DatabaseSync } from 'node:sqlite';

const SESSION_DAYS = 90;
const PAIRING_TTL_MS = 10 * 60 * 1000;
const MAX_BODY = 4 * 1024 * 1024;

class HttpError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

function nowMs() {
  return Date.now();
}

function sha256(value) {
  return crypto.createHash('sha256').update(value).digest('hex');
}

function randomToken(bytes = 32) {
  return crypto.randomBytes(bytes).toString('hex');
}

function normalizeEmail(value) {
  return String(value ?? '').trim().toLowerCase();
}

function hashPassword(password, salt = crypto.randomBytes(16).toString('hex')) {
  const hash = crypto.scryptSync(password, salt, 64).toString('hex');
  return `${salt}:${hash}`;
}

function verifyPassword(password, stored) {
  const [salt, expected] = String(stored).split(':');
  if (!salt || !expected) return false;
  const actual = crypto.scryptSync(password, salt, 64);
  const wanted = Buffer.from(expected, 'hex');
  return actual.length === wanted.length && crypto.timingSafeEqual(actual, wanted);
}

function mergeRecordList(a, b, key) {
  const map = new Map();
  for (const list of [a, b]) {
    if (!Array.isArray(list)) continue;
    for (const raw of list) {
      if (!raw || typeof raw !== 'object') continue;
      const id = raw[key];
      if (typeof id !== 'string' || !id) continue;
      const ts = Number.isFinite(Number(raw.updatedAt)) ? Number(raw.updatedAt) : 0;
      const rec = { ...raw, [key]: id, updatedAt: ts, deleted: raw.deleted === true };
      const existing = map.get(id);
      if (
        !existing ||
        ts > existing.ts ||
        (ts === existing.ts && rec.deleted && !existing.rec.deleted)
      ) {
        map.set(id, { ts, rec });
      }
    }
  }
  return [...map.values()]
    .sort((x, y) => y.ts - x.ts || String(x.rec[key]).localeCompare(String(y.rec[key])))
    .map((entry) => entry.rec);
}

export function mergeSyncStates(serverState, incomingState) {
  const a = serverState && typeof serverState === 'object' ? serverState : {};
  const b = incomingState && typeof incomingState === 'object' ? incomingState : {};
  const recentClearedAt = Math.max(Number(a.recentClearedAt) || 0, Number(b.recentClearedAt) || 0);
  const liked = mergeRecordList(a.liked, b.liked, 'videoId');
  const playlists = mergeRecordList(a.playlists, b.playlists, 'id');
  let recent = mergeRecordList(a.recent, b.recent, 'videoId');
  if (recentClearedAt > 0) {
    recent = recent.filter((r) => (Number(r.updatedAt) || 0) > recentClearedAt);
  }
  // Keep the server snapshot compact while retaining enough history for devices.
  recent = recent.filter((r) => r.deleted === true || typeof r.track === 'object').slice(0, 240);
  return { liked, playlists, recent, recentClearedAt };
}

export function createSyncServer({ dbPath = ':memory:' } = {}) {
  if (dbPath !== ':memory:') {
    fs.mkdirSync(path.dirname(path.resolve(dbPath)), { recursive: true });
  }
  const db = new DatabaseSync(dbPath);
  db.exec(`
    PRAGMA journal_mode = WAL;
    PRAGMA foreign_keys = ON;
    CREATE TABLE IF NOT EXISTS users (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      email TEXT NOT NULL UNIQUE,
      password_hash TEXT NOT NULL,
      created_at INTEGER NOT NULL
    );
    CREATE TABLE IF NOT EXISTS sessions (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      token_hash TEXT NOT NULL UNIQUE,
      user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      device_name TEXT NOT NULL DEFAULT '',
      platform TEXT NOT NULL DEFAULT '',
      created_at INTEGER NOT NULL,
      last_seen_at INTEGER NOT NULL
    );
    CREATE TABLE IF NOT EXISTS pairings (
      code TEXT PRIMARY KEY,
      secret_hash TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'pending',
      user_id INTEGER,
      device_name TEXT NOT NULL DEFAULT '',
      platform TEXT NOT NULL DEFAULT '',
      device_token TEXT,
      created_at INTEGER NOT NULL,
      expires_at INTEGER NOT NULL,
      claimed_at INTEGER
    );
    CREATE TABLE IF NOT EXISTS sync_states (
      user_id INTEGER PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
      state TEXT NOT NULL,
      rev INTEGER NOT NULL DEFAULT 0,
      updated_at INTEGER NOT NULL
    );
  `);

  const q = {
    userByEmail: db.prepare('SELECT * FROM users WHERE email = ?'),
    userById: db.prepare('SELECT id, email, created_at FROM users WHERE id = ?'),
    insertUser: db.prepare('INSERT INTO users (email, password_hash, created_at) VALUES (?, ?, ?)'),
    insertSession: db.prepare(
      'INSERT INTO sessions (token_hash, user_id, device_name, platform, created_at, last_seen_at) VALUES (?, ?, ?, ?, ?, ?)',
    ),
    sessionByHash: db.prepare(
      `SELECT s.id, s.user_id, s.device_name, s.platform, s.created_at, s.last_seen_at, u.email
       FROM sessions s JOIN users u ON u.id = s.user_id WHERE s.token_hash = ?`,
    ),
    touchSession: db.prepare('UPDATE sessions SET last_seen_at = ? WHERE id = ?'),
    deleteSession: db.prepare('DELETE FROM sessions WHERE token_hash = ?'),
    sessionsForUser: db.prepare(
      'SELECT id, device_name, platform, created_at, last_seen_at FROM sessions WHERE user_id = ? ORDER BY last_seen_at DESC',
    ),
    deleteSessionById: db.prepare('DELETE FROM sessions WHERE id = ? AND user_id = ?'),
    pairingByCode: db.prepare('SELECT * FROM pairings WHERE code = ?'),
    pairingBySecret: db.prepare('SELECT * FROM pairings WHERE secret_hash = ?'),
    insertPairing: db.prepare(
      `INSERT INTO pairings (code, secret_hash, device_name, platform, created_at, expires_at)
       VALUES (?, ?, ?, ?, ?, ?)`,
    ),
    approvePairing: db.prepare(
      `UPDATE pairings SET status = 'approved', user_id = ?, device_name = ?, platform = ?, device_token = ?
       WHERE code = ?`,
    ),
    claimPairing: db.prepare('UPDATE pairings SET device_token = NULL, claimed_at = ? WHERE code = ?'),
    deletePairing: db.prepare('DELETE FROM pairings WHERE code = ?'),
    syncState: db.prepare('SELECT state, rev, updated_at FROM sync_states WHERE user_id = ?'),
    upsertSyncState: db.prepare(
      `INSERT INTO sync_states (user_id, state, rev, updated_at) VALUES (?, ?, ?, ?)
       ON CONFLICT(user_id) DO UPDATE SET state = excluded.state, rev = excluded.rev, updated_at = excluded.updated_at`,
    ),
  };

  function createSession(userId, deviceName = '', platform = '', now = nowMs()) {
    const token = randomToken(32);
    q.insertSession.run(sha256(token), userId, String(deviceName).slice(0, 100), String(platform).slice(0, 60), now, now);
    return token;
  }

  function requireAuth(req, now = nowMs()) {
    const header = String(req.headers.authorization ?? '');
    if (!header.startsWith('Bearer ')) throw new HttpError(401, 'Oturum bulunamadı.');
    const token = header.slice(7).trim();
    if (!token) throw new HttpError(401, 'Oturum bulunamadı.');
    const tokenHash = sha256(token);
    const row = q.sessionByHash.get(tokenHash);
    if (!row) throw new HttpError(401, 'Oturum geçersiz veya süresi dolmuş.');
    if (now - Number(row.last_seen_at) > SESSION_DAYS * 24 * 60 * 60 * 1000) {
      q.deleteSession.run(tokenHash);
      throw new HttpError(401, 'Oturumun süresi dolmuş. Tekrar giriş yap.');
    }
    q.touchSession.run(now, row.id);
    return { ...row, tokenHash };
  }

  async function readJson(req) {
    let size = 0;
    const chunks = [];
    for await (const chunk of req) {
      size += chunk.length;
      if (size > MAX_BODY) throw new HttpError(413, 'İstek gövdesi çok büyük.');
      chunks.push(chunk);
    }
    if (chunks.length === 0) return {};
    let parsed;
    try {
      parsed = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    } catch {
      throw new HttpError(400, 'Geçersiz JSON.');
    }
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
      throw new HttpError(400, 'Geçersiz istek.');
    }
    return parsed;
  }

  function send(res, status, body) {
    const data = JSON.stringify(body);
    res.writeHead(status, {
      'content-type': 'application/json; charset=utf-8',
      'content-length': Buffer.byteLength(data),
      'cache-control': 'no-store',
      'access-control-allow-origin': '*',
      'access-control-allow-headers': 'authorization, content-type',
      'access-control-allow-methods': 'GET, POST, DELETE, OPTIONS',
    });
    res.end(data);
  }

  function userPayload(user) {
    return { id: user.id ?? user.user_id, email: user.email, createdAt: user.created_at };
  }

  async function handle(req, res) {
    if (req.method === 'OPTIONS') {
      res.writeHead(204, {
        'access-control-allow-origin': '*',
        'access-control-allow-headers': 'authorization, content-type',
        'access-control-allow-methods': 'GET, POST, DELETE, OPTIONS',
      });
      res.end();
      return;
    }
    const url = new URL(req.url ?? '/', 'http://localhost');
    const pathname = url.pathname.replace(/\/+$/, '') || '/';
    const method = req.method ?? 'GET';
    const now = nowMs();

    if (method === 'GET' && pathname === '/api/health') {
      send(res, 200, { ok: true, time: now });
      return;
    }

    if (method === 'POST' && pathname === '/api/auth/register') {
      const body = await readJson(req);
      const email = normalizeEmail(body.email);
      const password = String(body.password ?? '');
      if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || email.length > 254) {
        throw new HttpError(400, 'Geçerli bir e-posta adresi gir.');
      }
      if (password.length < 6 || password.length > 200) {
        throw new HttpError(400, 'Şifre en az 6 karakter olmalı.');
      }
      if (q.userByEmail.get(email)) throw new HttpError(409, 'Bu e-posta ile bir hesap zaten var.');
      const result = q.insertUser.run(email, hashPassword(password), now);
      const userId = Number(result.lastInsertRowid);
      const token = createSession(userId, body.deviceName ?? '', body.platform ?? '', now);
      send(res, 201, { token, user: userPayload({ id: userId, email, created_at: now }) });
      return;
    }

    if (method === 'POST' && pathname === '/api/auth/login') {
      const body = await readJson(req);
      const email = normalizeEmail(body.email);
      const password = String(body.password ?? '');
      const user = q.userByEmail.get(email);
      if (!user || !verifyPassword(password, user.password_hash)) {
        throw new HttpError(401, 'E-posta veya şifre hatalı.');
      }
      const token = createSession(user.id, body.deviceName ?? '', body.platform ?? '', now);
      send(res, 200, { token, user: userPayload(user) });
      return;
    }

    if (method === 'GET' && pathname === '/api/auth/me') {
      const session = requireAuth(req, now);
      send(res, 200, { user: userPayload(session) });
      return;
    }

    if (method === 'POST' && pathname === '/api/auth/logout') {
      const session = requireAuth(req, now);
      q.deleteSession.run(session.tokenHash);
      send(res, 200, { ok: true });
      return;
    }

    if (method === 'GET' && pathname === '/api/account/devices') {
      const session = requireAuth(req, now);
      const rows = q.sessionsForUser.all(session.user_id).map((row) => ({
        id: row.id,
        deviceName: row.device_name,
        platform: row.platform,
        createdAt: row.created_at,
        lastSeenAt: row.last_seen_at,
        current: row.id === session.id,
      }));
      send(res, 200, { devices: rows });
      return;
    }

    const deviceMatch = pathname.match(/^\/api\/account\/devices\/(\d+)$/);
    if (method === 'DELETE' && deviceMatch) {
      const session = requireAuth(req, now);
      q.deleteSessionById.run(Number(deviceMatch[1]), session.user_id);
      send(res, 200, { ok: true });
      return;
    }

    if (method === 'POST' && pathname === '/api/pair/start') {
      const body = await readJson(req);
      const expiresAt = now + PAIRING_TTL_MS;
      let code = '';
      for (let attempt = 0; attempt < 30; attempt++) {
        const candidate = String(crypto.randomInt(0, 1_000_000)).padStart(6, '0');
        const existing = q.pairingByCode.get(candidate);
        if (existing && existing.status === 'pending' && existing.expires_at > now) continue;
        if (existing) q.deletePairing.run(candidate);
        code = candidate;
        break;
      }
      if (!code) throw new HttpError(503, 'Şu anda eşleştirme kodu üretilemedi; tekrar dene.');
      const secret = randomToken(24);
      q.insertPairing.run(
        code,
        sha256(secret),
        String(body.deviceName ?? '').slice(0, 100),
        String(body.platform ?? '').slice(0, 60),
        now,
        expiresAt,
      );
      send(res, 201, { code, secret, expiresAt });
      return;
    }

    if (method === 'POST' && pathname === '/api/pair/approve') {
      const session = requireAuth(req, now);
      const body = await readJson(req);
      const code = String(body.code ?? '').trim();
      if (!/^\d{6}$/.test(code)) throw new HttpError(400, '6 haneli eşleştirme kodunu gir.');
      const pairing = q.pairingByCode.get(code);
      if (!pairing) throw new HttpError(404, 'Eşleştirme kodu bulunamadı.');
      if (pairing.expires_at < now) {
        q.deletePairing.run(code);
        throw new HttpError(410, 'Eşleştirme kodunun süresi doldu. Bilgisayarda yeni kod oluştur.');
      }
      if (pairing.status === 'approved') throw new HttpError(409, 'Bu kod zaten onaylanmış.');
      const deviceToken = randomToken(32);
      const deviceName = String(body.deviceName || pairing.device_name || 'OpenSora PC').slice(0, 100);
      const platform = String(body.platform || pairing.platform || '').slice(0, 60);
      q.approvePairing.run(session.user_id, deviceName, platform, deviceToken, code);
      send(res, 200, { ok: true, deviceName, platform });
      return;
    }

    if (method === 'POST' && pathname === '/api/pair/poll') {
      const body = await readJson(req);
      const secret = String(body.secret ?? '');
      if (!secret) throw new HttpError(400, 'Eksik eşleştirme bilgisi.');
      const pairing = q.pairingBySecret.get(sha256(secret));
      if (!pairing) throw new HttpError(404, 'Eşleştirme oturumu bulunamadı.');
      if (pairing.expires_at < now) {
        if (pairing.status === 'pending') q.deletePairing.run(pairing.code);
        throw new HttpError(410, 'Eşleştirme süresi doldu. Yeni kod oluştur.');
      }
      if (pairing.status === 'pending') {
        send(res, 200, { status: 'pending', expiresAt: pairing.expires_at });
        return;
      }
      if (pairing.claimed_at || !pairing.device_token) {
        throw new HttpError(409, 'Bu eşleştirme zaten kullanıldı.');
      }
      const user = q.userById.get(pairing.user_id);
      if (!user) {
        q.deletePairing.run(pairing.code);
        throw new HttpError(410, 'Hesap bulunamadı.');
      }
      const token = pairing.device_token;
      q.claimPairing.run(now, pairing.code);
      q.insertSession.run(
        sha256(token),
        user.id,
        pairing.device_name,
        pairing.platform,
        now,
        now,
      );
      send(res, 200, { status: 'approved', token, user: userPayload(user) });
      return;
    }

    if (method === 'GET' && pathname === '/api/sync') {
      const session = requireAuth(req, now);
      const row = q.syncState.get(session.user_id);
      if (!row) {
        send(res, 200, {
          state: { liked: [], playlists: [], recent: [], recentClearedAt: 0 },
          rev: 0,
          updatedAt: 0,
        });
        return;
      }
      let state;
      try {
        state = JSON.parse(row.state);
      } catch {
        state = { liked: [], playlists: [], recent: [], recentClearedAt: 0 };
      }
      send(res, 200, { state, rev: row.rev, updatedAt: row.updated_at });
      return;
    }

    if (method === 'POST' && pathname === '/api/sync') {
      const session = requireAuth(req, now);
      const body = await readJson(req);
      const incoming = body.state && typeof body.state === 'object' ? body.state : {};
      const row = q.syncState.get(session.user_id);
      let currentState = { liked: [], playlists: [], recent: [], recentClearedAt: 0 };
      let rev = 0;
      if (row) {
        rev = Number(row.rev) || 0;
        try {
          currentState = JSON.parse(row.state);
        } catch {
          currentState = { liked: [], playlists: [], recent: [], recentClearedAt: 0 };
        }
      }
      const merged = mergeSyncStates(currentState, incoming);
      const nextRev = rev + 1;
      q.upsertSyncState.run(session.user_id, JSON.stringify(merged), nextRev, now);
      send(res, 200, { state: merged, rev: nextRev, updatedAt: now });
      return;
    }

    throw new HttpError(404, 'Uç nokta bulunamadı.');
  }

  const server = http.createServer(async (req, res) => {
    try {
      await handle(req, res);
    } catch (error) {
      if (error instanceof HttpError) {
        send(res, error.status, { error: error.message });
      } else {
        console.error('[opensora-server]', error);
        send(res, 500, { error: 'Sunucu hatası.' });
      }
    }
  });

  return {
    server,
    db,
    close() {
      server.close();
      db.close();
    },
  };
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  const port = Number(process.env.PORT ?? 8787);
  const host = process.env.HOST ?? '127.0.0.1';
  const dbPath = process.env.DATA_FILE ?? path.join(path.dirname(fileURLToPath(import.meta.url)), 'data', 'opensora.sqlite');
  const { server } = createSyncServer({ dbPath });
  server.listen(port, host, () => {
    console.log(`OpenSora sync server listening on http://${host}:${port} (db: ${dbPath})`);
  });
}
