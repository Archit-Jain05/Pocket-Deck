// PocketDesk sync server. One file, no dependencies: Node 24's built-in SQLite and crypto.
// It keeps one settings document per account (the newest edit wins) and the Cat Hop leaderboard.
//
//   POST /api/signup {email, password, name, invite}   open to anyone; with INVITE_CODE set, only whoever has the code
//   POST /api/login  {email, password} -> {token, name}
//   POST /api/sync   {updated, data}   -> {updated, data}   (Bearer token) the newer copy of the settings wins
//   POST /api/score  {score}           -> {best, rank}      (Bearer token) keeps each account's best
//   GET  /api/leaderboard              -> {top: [{name, score, me}], me: {rank, score}}   (Bearer token)
//   POST /api/delete {password}        the account and everything kept for it (Bearer token)
//   GET  /api/health
import { createServer } from 'node:http';
import { DatabaseSync } from 'node:sqlite';
import { createHash, randomBytes, scryptSync, timingSafeEqual } from 'node:crypto';

const MAX_BODY = 512 * 1024;
const MAX_SETTINGS = 256 * 1024; // a layout of many pages is a few KB
const MAX_SCORE = 10_000_000;
const TOP = 20;

export function open(path) {
  const db = new DatabaseSync(path);
  db.exec(`PRAGMA journal_mode=WAL;
    CREATE TABLE IF NOT EXISTS users(id INTEGER PRIMARY KEY, email TEXT UNIQUE NOT NULL, hash TEXT NOT NULL, name TEXT NOT NULL COLLATE NOCASE UNIQUE);
    CREATE TABLE IF NOT EXISTS tokens(hash TEXT PRIMARY KEY, user INTEGER NOT NULL, created INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS settings(user INTEGER PRIMARY KEY, updated INTEGER NOT NULL, data TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS scores(user INTEGER PRIMARY KEY, best INTEGER NOT NULL, at INTEGER NOT NULL);
    CREATE INDEX IF NOT EXISTS scores_best ON scores(best DESC, at);`);
  return db;
}

// Strictly increasing, so two scores in the same millisecond still have an order (the earlier holds a tied place).
let lastAt = 0;
const stamp = () => (lastAt = Math.max(Date.now(), lastAt + 1));

const sha = (s) => createHash('sha256').update(s).digest('hex');

function hashPassword(pw) {
  const salt = randomBytes(16);
  return `${salt.toString('hex')}:${scryptSync(pw, salt, 64).toString('hex')}`;
}

function checkPassword(pw, stored) {
  const [salt, hash] = stored.split(':');
  return timingSafeEqual(scryptSync(pw, Buffer.from(salt, 'hex'), 64), Buffer.from(hash, 'hex'));
}

class HttpError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

// ponytail: in-memory login throttle, resets on restart; fine for a household and a few friends.
const fails = new Map();
function throttle(ip) {
  const f = fails.get(ip);
  if (f && f.n >= 10 && Date.now() - f.at < 15 * 60_000) throw new HttpError(429, 'Too many tries. Wait 15 minutes.');
}
function failed(ip) {
  const f = fails.get(ip);
  if (fails.size > 10_000) fails.clear();
  fails.set(ip, { n: f && Date.now() - f.at < 15 * 60_000 ? f.n + 1 : 1, at: Date.now() });
}

const sameText = (a, b) => timingSafeEqual(createHash('sha256').update(a).digest(), createHash('sha256').update(b).digest());

function issueToken(db, user) {
  const token = randomBytes(32).toString('base64url');
  db.prepare('INSERT INTO tokens(hash, user, created) VALUES(?,?,?)').run(sha(token), user, Date.now());
  return token;
}

function credentials(body) {
  const email = String(body.email ?? '').trim().toLowerCase();
  const password = String(body.password ?? '');
  if (!email.includes('@')) throw new HttpError(400, 'Enter your email.');
  if (password.length < 8) throw new HttpError(400, 'Use a password of at least 8 characters.');
  return { email, password };
}

/** The name on the leaderboard: 2 to 20 letters, digits, spaces, dots, dashes or underscores. */
function displayName(raw) {
  const name = String(raw ?? '').trim().replace(/\s+/g, ' ');
  if (!/^[\p{L}\p{N} ._-]{2,20}$/u.test(name)) throw new HttpError(400, 'Pick a name of 2 to 20 letters, digits, spaces, dots or dashes.');
  return name;
}

function signedIn(db, headers) {
  const token = String(headers.authorization ?? '').replace(/^Bearer /, '');
  const t = token && db.prepare('SELECT user FROM tokens WHERE hash=?').get(sha(token));
  if (!t) throw new HttpError(401, 'Sign in again.');
  return t.user;
}

/** 1 for the top score; accounts with the same score share the earlier one's place. */
function rankOf(db, user) {
  const mine = db.prepare('SELECT best, at FROM scores WHERE user=?').get(user);
  if (!mine) return null;
  const ahead = db.prepare('SELECT COUNT(*) n FROM scores WHERE best>? OR (best=? AND (at<? OR (at=? AND user<?)))').get(mine.best, mine.best, mine.at, mine.at, user).n;
  return { rank: ahead + 1, score: mine.best };
}

export function handle(db, route, body, headers, ip) {
  if (route === 'GET /api/health') return { ok: true };

  if (route === 'POST /api/signup') {
    throttle(ip);
    const { email, password } = credentials(body);
    const name = displayName(body.name);
    const invite = String(process.env.INVITE_CODE ?? '').trim();
    if (invite) {
      const given = String(body.invite ?? '').trim();
      if (!given) throw new HttpError(403, 'Creating an account here needs an invite code. Ask whoever runs this server.');
      if (!sameText(given, invite)) {
        failed(ip);
        throw new HttpError(403, 'That invite code is wrong.');
      }
    }
    if (db.prepare('SELECT 1 FROM users WHERE email=?').get(email)) throw new HttpError(409, 'That email already has an account. Sign in instead.');
    if (db.prepare('SELECT 1 FROM users WHERE name=?').get(name)) throw new HttpError(409, 'That name is taken. Pick another.');
    const { lastInsertRowid } = db.prepare('INSERT INTO users(email, hash, name) VALUES(?,?,?)').run(email, hashPassword(password), name);
    return { token: issueToken(db, Number(lastInsertRowid)), name };
  }

  if (route === 'POST /api/login') {
    throttle(ip);
    const { email, password } = credentials(body);
    const u = db.prepare('SELECT id, hash, name FROM users WHERE email=?').get(email);
    if (!u || !checkPassword(password, u.hash)) {
      failed(ip);
      throw new HttpError(401, 'Wrong email or password.');
    }
    return { token: issueToken(db, u.id), name: u.name };
  }

  if (route === 'POST /api/sync') {
    const user = signedIn(db, headers);
    const updated = Number.isInteger(body.updated) ? body.updated : 0;
    const have = db.prepare('SELECT updated, data FROM settings WHERE user=?').get(user);
    if (body.data && typeof body.data === 'object' && (!have || updated > have.updated)) {
      const data = JSON.stringify(body.data);
      if (data.length > MAX_SETTINGS) throw new HttpError(413, 'Those settings are too big to keep.');
      db.prepare('INSERT OR REPLACE INTO settings(user, updated, data) VALUES(?,?,?)').run(user, updated, data);
      return { updated, data: body.data };
    }
    // The stored copy is newer (or the same, or the phone sent none): that is the answer.
    return have ? { updated: have.updated, data: JSON.parse(have.data) } : { updated: 0, data: null };
  }

  if (route === 'POST /api/score') {
    const user = signedIn(db, headers);
    const score = body.score;
    if (!Number.isInteger(score) || score < 0 || score > MAX_SCORE) throw new HttpError(400, 'That score isn\'t valid.');
    // ponytail: the phone is trusted; a cheat would need a signed-in account, and this is for friends.
    const best = db.prepare('SELECT best FROM scores WHERE user=?').get(user);
    if (!best || score > best.best) db.prepare('INSERT OR REPLACE INTO scores(user, best, at) VALUES(?,?,?)').run(user, score, stamp());
    return { best: Math.max(score, best?.best ?? 0), rank: rankOf(db, user).rank };
  }

  if (route === 'GET /api/leaderboard') {
    const user = signedIn(db, headers);
    const top = db
      .prepare('SELECT u.id, u.name, s.best FROM scores s JOIN users u ON u.id=s.user ORDER BY s.best DESC, s.at, s.user LIMIT ?')
      .all(TOP)
      .map((r) => ({ name: r.name, score: r.best, me: r.id === user }));
    return { top, me: rankOf(db, user) };
  }

  if (route === 'POST /api/delete') {
    const user = signedIn(db, headers);
    throttle(ip);
    // The password again, so a phone left unlocked isn't enough. 403, since 401 would sign the phone out.
    if (!checkPassword(String(body.password ?? ''), db.prepare('SELECT hash FROM users WHERE id=?').get(user).hash)) {
      failed(ip);
      throw new HttpError(403, 'Wrong password.');
    }
    db.exec('BEGIN');
    try {
      for (const sql of ['DELETE FROM settings WHERE user=?', 'DELETE FROM scores WHERE user=?', 'DELETE FROM tokens WHERE user=?', 'DELETE FROM users WHERE id=?']) db.prepare(sql).run(user);
      db.exec('COMMIT');
    } catch (e) {
      db.exec('ROLLBACK');
      throw e;
    }
    db.exec('VACUUM; PRAGMA wal_checkpoint(TRUNCATE);'); // deleted rows linger in free pages until the file is rewritten
    return { ok: true };
  }

  throw new HttpError(404, 'Not found.');
}

export function serve(db, port) {
  const server = createServer((req, res) => {
    const chunks = [];
    let size = 0;
    req.on('data', (c) => {
      size += c.length;
      if (size > MAX_BODY) req.destroy();
      else chunks.push(c);
    });
    req.on('end', () => {
      let status = 200;
      let out;
      try {
        const text = Buffer.concat(chunks).toString('utf8');
        const body = text ? JSON.parse(text) : {};
        const ip = req.headers['cf-connecting-ip'] ?? req.socket.remoteAddress;
        out = handle(db, `${req.method} ${req.url.split('?')[0]}`, body, req.headers, ip);
      } catch (e) {
        status = e.status ?? (e instanceof SyntaxError ? 400 : 500);
        out = { error: status === 500 ? 'Server error.' : e.message };
        if (status === 500) console.error(e);
      }
      res.writeHead(status, { 'content-type': 'application/json' });
      res.end(JSON.stringify(out));
    });
  });
  return new Promise((ok) => server.listen(port, () => ok(server)));
}

if (import.meta.url === `file://${process.argv[1]}` || process.argv[1]?.endsWith('server.mjs')) {
  const port = Number(process.env.PORT ?? 8081);
  await serve(open(process.env.DB ?? '/data/pocketdesk.db'), port);
  console.log(`PocketDesk sync listening on ${port}`);
}
