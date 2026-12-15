// node server/test.mjs: accounts, settings (the newer copy wins), the leaderboard, deleting.
import assert from 'node:assert/strict';
import { open, handle } from './server.mjs';

const db = open(':memory:');
const call = (route, body, token, ip = '1.2.3.4') => handle(db, route, body, token ? { authorization: `Bearer ${token}` } : {}, ip);
const signup = (email, name, invite = '') => call('POST /api/signup', { email, password: 'longenough', name, invite });

// Accounts: open to anyone, names are unique without regard to case, passwords are checked.
assert.throws(() => signup('a@x.in', 'A'), /2 to 20/);
assert.throws(() => signup('nobody', 'Someone'), /email/);
const a = signup('A@x.in', 'Archit');
assert.equal(a.name, 'Archit');
assert.throws(() => signup('b@x.in', 'archit'), /taken/);
assert.throws(() => signup('a@x.in', 'Other'), /already has an account/);
const b = signup('b@x.in', 'Bhavya');
assert.throws(() => call('POST /api/login', { email: 'a@x.in', password: 'wrongpass' }, null, '9.9.9.9'), /Wrong email/);
const phone2 = call('POST /api/login', { email: 'a@x.in', password: 'longenough' });
assert.equal(phone2.name, 'Archit');
assert.throws(() => call('POST /api/sync', {}, 'nope'), /Sign in again/);

// With an invite code set, only whoever has it can sign up.
process.env.INVITE_CODE = 'friends';
assert.throws(() => signup('c@x.in', 'Carol'), /invite code/);
assert.throws(() => signup('c@x.in', 'Carol', 'wrong'), /wrong/);
assert.equal(signup('c@x.in', 'Carol', 'friends').name, 'Carol');
delete process.env.INVITE_CODE;

// Settings: nothing yet; a phone's copy is kept; a newer one wins; an older one gets the newer back.
assert.deepEqual(call('POST /api/sync', { updated: 0 }, a.token), { updated: 0, data: null });
assert.deepEqual(call('POST /api/sync', { updated: 100, data: { layout: 'one' } }, a.token), { updated: 100, data: { layout: 'one' } });
assert.deepEqual(call('POST /api/sync', { updated: 0 }, phone2.token), { updated: 100, data: { layout: 'one' } });
assert.deepEqual(call('POST /api/sync', { updated: 50, data: { layout: 'stale' } }, phone2.token), { updated: 100, data: { layout: 'one' } });
assert.deepEqual(call('POST /api/sync', { updated: 200, data: { layout: 'two' } }, phone2.token), { updated: 200, data: { layout: 'two' } });
assert.deepEqual(call('POST /api/sync', { updated: 100, data: { layout: 'one' } }, a.token).data, { layout: 'two' });
assert.equal(call('POST /api/sync', { updated: 0 }, b.token).data, null); // each account its own
assert.throws(() => call('POST /api/sync', { updated: 9, data: { big: 'x'.repeat(300_000) } }, b.token), /too big/);

// Scores: the best is kept, ranks count, the board is in order and marks you.
assert.throws(() => call('POST /api/score', { score: -1 }, a.token), /valid/);
assert.throws(() => call('POST /api/score', { score: 1.5 }, a.token), /valid/);
assert.deepEqual(call('POST /api/score', { score: 500 }, a.token), { best: 500, rank: 1 });
assert.deepEqual(call('POST /api/score', { score: 300 }, a.token), { best: 500, rank: 1 }); // a worse run changes nothing
assert.deepEqual(call('POST /api/score', { score: 817 }, b.token), { best: 817, rank: 1 });
let board = call('GET /api/leaderboard', {}, a.token);
assert.deepEqual(board.top, [{ name: 'Bhavya', score: 817, me: false }, { name: 'Archit', score: 500, me: true }]);
assert.deepEqual(board.me, { rank: 2, score: 500 });
assert.throws(() => call('GET /api/leaderboard', {}, 'nope'), /Sign in again/);
assert.deepEqual(call('POST /api/score', { score: 817 }, a.token), { best: 817, rank: 2 }); // a tie: the earlier holds the place

// Deleting: the password is needed, and the account, settings and score go.
assert.throws(() => call('POST /api/delete', { password: 'nope-nope' }, b.token), /Wrong password/);
call('POST /api/delete', { password: 'longenough' }, b.token);
assert.throws(() => call('POST /api/sync', {}, b.token), /Sign in again/);
board = call('GET /api/leaderboard', {}, a.token);
assert.deepEqual(board.top.map((r) => r.name), ['Archit']);
assert.equal(db.prepare('SELECT COUNT(*) n FROM settings').get().n, 1);
signup('b@x.in', 'Bhavya'); // the name and email are free again

console.log('PocketDesk server: all good');
