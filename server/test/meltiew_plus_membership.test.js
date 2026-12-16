import assert from 'node:assert/strict';
import { test } from 'node:test';
import { openDb } from '../src/db.js';
import { addUtcMonths, createMembership, plusPlan } from '../src/membership.js';

const utc = (s) => Date.parse(s);

function fixture(t) {
  const db = openDb(':memory:');
  t.after(() => db.close());
  const user = Number(db.prepare("INSERT INTO users (username,pass_hash,display_name,created_at) VALUES ('fixture','','Fixture',0)").run().lastInsertRowid);
  const pay = db.prepare("INSERT INTO payments (id,user_id,pack_id,pieces,amount,status,created_at,purpose,amount_minor) VALUES (?,?,?,0,?,'paid',?,'plus',?)");
  const tx = (work) => {
    db.exec('BEGIN IMMEDIATE');
    try {
      const result = work();
      db.exec('COMMIT');
      return result;
    } catch (e) {
      db.exec('ROLLBACK');
      throw e;
    }
  };
  let fail = false;
  const wallet = (id) => db.prepare('SELECT pieces,orbs FROM users WHERE id=?').get(id);
  const m = createMembership({
    db, tx, wallet, checkoutEnabled: () => false,
    change(id, currency, delta) {
      assert.equal(currency,'pieces');
      db.prepare('UPDATE users SET pieces=pieces+? WHERE id=?').run(delta,id);
      if (fail) throw new Error('test rollback');
    },
  });
  return {
    m, db, wallet, user, failChange: () => { fail = true; },
    grant(id, term, at) {
      const p = plusPlan(term);
      return tx(() => {
        pay.run(id,user,term,(p.price_minor/100).toFixed(2),at,p.price_minor);
        return m.grant(user,id,p,at);
      });
    },
    revoke: (id,at) => tx(() => m.revoke(id,at)),
  };
}

test('calendar terms clamp day of month and preserve the UTC wall clock', () => {
  assert.equal(addUtcMonths(utc('2032-01-31T12:15:10.123Z'),1),utc('2032-02-29T12:15:10.123Z'));
  assert.equal(addUtcMonths(utc('2032-02-29T12:15:10.123Z'),12),utc('2033-02-28T12:15:10.123Z'));
  assert.equal(addUtcMonths(utc('2033-01-31T23:59:59.999Z'),1),utc('2033-02-28T23:59:59.999Z'));
});

test('prepaid terms extend access, revoking one preserves the other paid term', (t) => {
  const {m,user,grant,revoke} = fixture(t);
  const now = utc('2032-01-31T12:15:10.123Z');
  assert.equal(m.plusExpiry(user,now),0);
  grant('month','month',now);
  grant('year','year',now+1);
  assert.equal(m.plusExpiry(user,now+1),utc('2033-02-28T12:15:10.123Z'));
  const mid = utc('2032-02-15T08:13:00Z');
  revoke('month',mid);
  assert.equal(m.plusExpiry(user,mid),utc('2033-02-15T08:13:00Z'));
  assert.equal(m.plusExpiry(user,utc('2033-02-15T08:13:00Z')),0);
  revoke('year',mid+1);
  assert.equal(m.isPlus(user,mid+1),false);
  assert.equal(m.plusStatus(user,mid+1).expires_at,null);
});

test('UTC daily grant is idempotent and keeps earned Pieces on same-day revocation', (t) => {
  const {m,user,wallet,grant,revoke} = fixture(t);
  const dayEnd = utc('2032-02-28T23:59:59.999Z');
  const next = dayEnd+1;
  assert.deepEqual(m.claimDailyPieces(user,dayEnd),{day:'2032-02-28',granted:2,limit:2,next_at:next,delta:2});
  assert.equal(m.claimDailyPieces(user,dayEnd).delta,0);
  assert.equal(m.claimDailyPieces(user,next).delta,2);
  grant('upgrade','month',next+1);
  assert.equal(m.plusStatus(user,next+1).daily.granted,2);
  assert.equal(m.claimDailyPieces(user,next+1).delta,10);
  assert.equal(m.claimDailyPieces(user,next+1).delta,0);
  revoke('upgrade',next+2);
  assert.deepEqual(m.claimDailyPieces(user,next+2),{
    day:'2032-02-29',granted:12,limit:2,next_at:utc('2032-03-01T00:00:00Z'),delta:0,
  });
  assert.deepEqual(fixtureBalance(wallet(user)),{pieces:14,orbs:0});
  assert.equal(m.claimDailyPieces(user,utc('2032-03-01T00:00:00Z')).delta,2);
});

test('wallet and daily row roll back together on failure', (t) => {
  const {m,user,wallet,failChange} = fixture(t);
  const now = utc('2033-01-12T00:00:00Z');
  failChange();
  assert.throws(() => m.claimDailyPieces(user,now),/test rollback/);
  assert.deepEqual(fixtureBalance(wallet(user)),{pieces:0,orbs:0});
  assert.equal(m.plusStatus(user,now).daily.granted,0);
});

function fixtureBalance(row) {
  return { ...row };
}
