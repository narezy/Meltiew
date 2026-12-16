import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import { once } from 'node:events';
import http from 'node:http';
import { setTimeout as wait } from 'node:timers/promises';
import { startServer } from '../src/index.js';
import { addUtcMonths } from '../src/membership.js';

const secret = 'meltiew-fixture-secret';
const merchantKey = 'meltiew-fixture-key';
const callback = '/api/payments/rollypay/callback';
const users = {};
const invoices = [];
const nonces = new Set();
let app, provider, base, providerBase, override, hold;
const notices = [];

async function call(method, route, body, token, headers = {}) {
  const r = await fetch(base + route, {
    method,
    headers: {
      'content-type': 'application/json', 'x-client': 'web', 'x-lang': 'en',
      ...(token ? { authorization: 'Bearer ' + token } : {}), ...headers,
    },
    body: typeof body === 'string' ? body : body === undefined ? undefined : JSON.stringify(body),
  });
  const result = await r.json();
  return { status: r.status, data: result };
}

async function event(invoice, type = 'payment.paid', patch = {}, opts = {}) {
  const status = type === 'refund_request.completed' ? 'refunded' : type.split('.')[1];
  const raw = JSON.stringify({
    event_type: type, payment_id: invoice.payment_id, order_id: invoice.order_id, status,
    amount: invoice.amount, currency: 'RUB', test: false, ...patch,
  });
  const timestamp = String(Math.floor(Date.now() / 1000) + (opts.shift || 0));
  const signature = crypto.createHmac('sha256', secret).update(timestamp + '.' + raw).digest('hex');
  return call('POST', callback, raw, undefined, {
    'x-timestamp': timestamp, 'x-signature': opts.badSignature ? '0'.repeat(64) : signature,
    ...(opts.testHeader ? { 'x-test-mode': 'true' } : {}),
  });
}

function config(name, value) {
  app.db.prepare('INSERT OR REPLACE INTO config (key, value) VALUES (?, ?)').run(name, String(value));
}

async function buy(account, plan) {
  const previous = invoices.length;
  const r = await call('POST', '/api/pay/plus', { plan, user_id: 0, amount: '0.01' }, account.token);
  assert.equal(r.status, 200, JSON.stringify(r.data));
  assert.equal(invoices.length, previous + 1);
  const invoice = invoices.at(-1);
  assert.deepEqual(r.data, { id: invoice.order_id, pay_url: invoice.pay_url });
  assert.equal(invoice.amount, plan === 'month' ? '100.00' : '700.00');
  return invoice;
}

async function plus(account) {
  const result = await call('GET', '/api/me/plus', undefined, account.token);
  assert.equal(result.status, 200, JSON.stringify(result.data));
  return result.data;
}

async function order(account, invoice) {
  const result = await call('GET', '/api/pay/' + invoice.order_id, undefined, account.token);
  assert.equal(result.status, 200, JSON.stringify(result.data));
  return result.data;
}

before(async () => {
  for (const k of Object.keys(process.env)) {
    if (k.startsWith('ROLLYPAY_') || k.startsWith('MELTIEW_SMTP_') || k === 'MELTIEW_MAIL_FROM' || k === 'MELTIEW_SITE') delete process.env[k];
  }
  provider = http.createServer(async (req, res) => {
    try {
      assert.equal(req.method, 'POST');
      assert.equal(req.url, '/api/v1/payments');
      assert.equal(req.headers['x-api-key'], merchantKey);
      const nonce = req.headers['x-nonce'];
      assert.match(nonce, /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/);
      assert.ok(!nonces.has(nonce));
      nonces.add(nonce);
      const chunks = [];
      for await (const chunk of req) chunks.push(chunk);
      const body = JSON.parse(Buffer.concat(chunks).toString('utf8'));
      assert.equal(body.payment_currency, 'RUB');
      assert.ok(!body.test);
      assert.ok(['100.00','700.00'].includes(body.amount));
      assert.equal(body.success_redirect_url, base + '/wallet?paid=' + body.order_id);
      assert.equal(body.fail_redirect_url, base + '/wallet?failed=' + body.order_id);
      const invoice = {
        status: 'created', order_id: body.order_id, amount: body.amount, payment_currency: 'RUB',
        payment_id: 'fixture_' + invoices.length, pay_url: 'https://pay.rollypay.io/pay/fixture_' + invoices.length,
      };
      invoices.push(invoice);
      if (hold) await hold;
      res.writeHead(200, { 'content-type': 'application/json' }).end(JSON.stringify({ ...invoice, ...override }));
    } catch (e) {
      res.writeHead(400, { 'content-type': 'application/json' }).end(JSON.stringify({ fixture_error: e.message }));
    }
  });
  provider.listen(0, '127.0.0.1');
  await once(provider, 'listening');
  providerBase = 'http://127.0.0.1:' + provider.address().port + '/api/v1';
  app = startServer({ port: 0, host: '127.0.0.1', dbFile: ':memory:', owner: 'plus_operator' });
  await once(app.server, 'listening');
  base = 'http://127.0.0.1:' + app.server.address().port;
  config('rollypay_base', providerBase);
  config('rollypay_api_key', merchantKey);
  config('rollypay_secret', secret);
  config('site_url', base);
  app.hub.notifyMeltiewPlus = (id) => {
    app.db.exec('BEGIN');
    app.db.exec('ROLLBACK');
    notices.push([id, app.hub.economy.isPlus(id)]);
  };
  for (const name of ['plus_operator', 'plus_buyer', 'plus_second', 'plus_third']) {
    const r = await call('POST','/api/register',{
      username:name, password:'only-for-loopback', birthdate:'2000-01-01',
    });
    assert.equal(r.status, 200, JSON.stringify(r.data));
    users[name] = { id:r.data.user.id, token:r.data.token };
  }
});

after(async () => {
  await app?.close();
  if (provider?.listening) await new Promise((resolve) => provider.close(resolve));
});

test('one-time checkout is off by default, owner-only opt-in, and old Pieces sales are retired', async () => {
  const owner = users.plus_operator, player = users.plus_buyer;
  const p = await plus(player);
  assert.deepEqual(p.plans, [
    { id: 'month', price_minor: 10000, currency: 'RUB' },
    { id: 'year', price_minor: 70000, currency: 'RUB' },
  ]);
  assert.equal(p.active, false);
  assert.equal(p.expires_at, null);
  assert.equal(p.renewal, 'manual');
  assert.equal(p.checkout_enabled, false);
  assert.equal((await call('GET','/api/me/plus')).status, 401);
  assert.equal((await call('POST','/api/pay/plus',{plan:'month'},player.token)).status,503);
  assert.equal(invoices.length,0);
  assert.deepEqual((await call('GET','/api/pay/packs')).data,{packs:[],payments:false});
  assert.equal((await call('POST','/api/pay',{pack:'p50'},player.token)).status,410);
  assert.equal((await call('POST','/api/admin/payments/config',{plus_enabled:true},player.token)).status,403);
  assert.equal((await call('POST','/api/admin/payments/config',{plus_enabled:'true'},owner.token)).status,400);
  assert.equal((await call('POST','/api/admin/payments/config',{plus_enabled:true},owner.token)).status,200);
  assert.equal((await plus(player)).checkout_enabled,true);
  assert.equal((await call('POST','/api/pay/plus',{plan:'quarter'},player.token)).status,400);
  assert.equal(invoices.length,0);
  config('rollypay_test','1');
  assert.equal((await plus(player)).checkout_enabled,false);
  assert.equal((await call('POST','/api/pay/plus',{plan:'month'},player.token)).status,503);
  config('rollypay_test', '0');
});

test('signed one-time fulfillment validates stored amount and provider, grants once, and tops up daily Pieces only on a visit', async () => {
  const player = users.plus_buyer;
  const initial = await plus(player);
  assert.equal(initial.wallet.pieces,2);
  assert.equal(initial.daily.granted,2);
  const invoice = await buy(player,'month');
  assert.equal((await order(player, invoice)).purpose,'plus');
  assert.equal((await order(player, invoice)).pieces,0);
  assert.equal((await plus(player)).active,false);
  assert.equal((await call('GET','/api/pay/'+invoice.order_id,undefined,users.plus_second.token)).status,404);
  assert.equal((await event(invoice,'payment.paid',{}, {badSignature:true})).status,401);
  assert.equal((await event(invoice,'payment.paid',{}, {shift:-7200})).status,401);
  assert.equal((await event(invoice,'payment.paid',{amount:'99.99'})).data.error,'bad_amount');
  assert.equal((await event(invoice,'payment.paid',{currency:'EUR'})).data.error,'bad_amount');
  assert.equal((await event(invoice,'payment.paid',{payment_id:'unrelated_fixture'})).data.error,'bad_payment');
  assert.equal((await event(invoice,'payment.paid',{test:true})).data.ignored,'test');
  assert.equal((await event(invoice,'payment.underpaid',{status:'processing'})).status,200);
  assert.equal((await order(player,invoice)).status,'processing');
  assert.equal((await plus(player)).active,false);
  const replies = await Promise.all([event(invoice),event(invoice)]);
  assert.ok(replies.every(x=>x.status===200));
  const detail = await order(player, invoice);
  assert.equal(detail.status,'paid');
  assert.equal(detail.plan,'month');
  const current = await plus(player);
  const saved = app.db.prepare('SELECT paid_at FROM payments WHERE id=?').get(invoice.order_id);
  assert.equal(current.expires_at,addUtcMonths(saved.paid_at,1));
  assert.deepEqual(notices,[[player.id,true]]);
  assert.equal(current.active,true);
  assert.equal(current.wallet.pieces,2);
  assert.equal(current.daily.limit,12);
  assert.equal(current.daily.granted,2);
  const visit = await call('GET','/api/me',undefined,player.token);
  assert.equal(visit.data.daily_pieces.delta,10);
  assert.equal(visit.data.user.wallet.pieces,12);
  assert.equal(visit.data.user.meltiew_plus,true);
  assert.equal((await call('GET','/api/me',undefined,player.token)).data.daily_pieces.delta,0);
  assert.equal((await event(invoice,'refund_request.completed')).status,200);
  assert.equal((await event(invoice,'payment.refunded')).data.ignored,'reversed');
  assert.equal((await event(invoice)).data.ignored,'reversed');
  assert.equal((await order(player,invoice)).status,'refunded');
  const revoked = await plus(player);
  assert.equal(revoked.active,false);
  assert.equal(revoked.wallet.pieces,12);
  assert.equal(revoked.daily.granted,12);
  assert.equal(revoked.daily.limit,2);
  assert.deepEqual(notices,[[player.id,true],[player.id,false]]);
});

test('verified late paid after expiry works for the yearly term, while reversal before settlement stays terminal', async () => {
  const player = users.plus_second;
  const invoice = await buy(player,'year');
  assert.equal((await event(invoice,'payment.expired')).status,200);
  assert.equal((await order(player,invoice)).status,'expired');
  assert.equal((await event(invoice)).status,200);
  const current = await plus(player);
  assert.equal(current.expires_at,addUtcMonths(app.db.prepare('SELECT paid_at FROM payments WHERE id=?').get(invoice.order_id).paid_at,12));
  const third = users.plus_third;
  const reversed = await buy(third,'month');
  assert.equal((await event(reversed,'payment.chargeback')).status,200);
  assert.equal((await event(reversed)).data.ignored,'reversed');
  assert.equal((await order(third,reversed)).status,'chargeback');
  assert.equal((await plus(third)).active,false);
  assert.equal((await plus(third)).wallet.pieces,2);
});

test('a provider callback racing the create reply cannot roll the order back to created', async () => {
  const player = users.plus_third;
  const count = invoices.length;
  let release;
  hold = new Promise((resolve) => { release = resolve; });
  const pending = call('POST','/api/pay/plus',{plan:'month'},player.token);
  try {
    for(let i=0;i<60 && invoices.length===count;i++) await wait(10);
    assert.equal(invoices.length,count+1);
    const invoice = invoices.at(-1);
    assert.equal((await event(invoice)).status,200);
    release();
    assert.equal((await pending).status,200);
    assert.equal((await order(player,invoice)).status,'paid');
    assert.equal((await plus(player)).active,true);
  } finally {
    release();
    hold = undefined;
    await pending;
  }
});

test('mismatched provider response cannot redirect a buyer or activate membership', async () => {
  const player = users.plus_buyer;
  override = { amount:'700.00' };
  try {
    const r = await call('POST','/api/pay/plus',{plan:'month'},player.token);
    assert.equal(r.status,502);
    assert.equal(r.data.error,'payments_down');
    assert.equal((await plus(player)).active,false);
    assert.equal((await order(player,invoices.at(-1))).status,'failed');
  } finally { override = undefined; }
});

test('historical invoices still settle or refund once and sandbox legacy mode stays isolated from Plus', async () => {
  const player = users.plus_buyer;
  const insert = app.db.prepare('INSERT INTO payments (id,user_id,pack_id,pieces,amount,status,created_at) VALUES (?,?,?,?,?,?,?)');
  const a = {order_id:'legacy_order',payment_id:'legacy_provider', amount:'49.00'};
  insert.run(a.order_id,player.id,'p50',50,a.amount,'created',Date.now());
  const before = (await plus(player)).wallet.pieces;
  assert.equal((await event(a,'payment.paid',{test:true})).data.ignored,'test');
  config('rollypay_test','1');
  assert.equal((await event(a,'payment.paid',{test:true}, {testHeader:true})).status,200);
  config('rollypay_test','0');
  assert.equal((await order(player,a)).purpose,'pieces');
  assert.equal((await plus(player)).wallet.pieces,before+50);
  assert.equal((await event(a)).status,200);
  assert.equal((await event(a,'payment.refunded')).status,200);
  assert.equal((await event(a,'payment.canceled')).data.ignored,'reversed');
  assert.equal((await event(a)).data.ignored,'reversed');
  assert.equal((await order(player,a)).status,'refunded');
  assert.equal((await plus(player)).wallet.pieces,before);
  const old = {order_id:'previously_reversed',payment_id:'previously_reversed_provider',amount:'49.00'};
  insert.run(old.order_id,player.id,'p50',50,old.amount,'canceled',Date.now());
  app.db.prepare("INSERT INTO wallet_log(user_id,currency,delta,reason,ref,created_at) VALUES (?,'pieces',50,'purchase',?,?), (?,'pieces',-50,'refunded',?,?)")
    .run(player.id,old.order_id,Date.now()-1,player.id,old.order_id,Date.now());
  assert.equal((await event(old)).data.ignored,'reversed');
  assert.equal((await plus(player)).wallet.pieces,before);
});


test('previously created Plus invoices use their stored RUB amount rather than the current price', async () => {
  const player = users.plus_buyer;
  const invoice = { order_id:'older_plus_price', payment_id:'older_plus_provider', amount:'95.00' };
  app.db.prepare(`
    INSERT INTO payments (id,user_id,pack_id,pieces,amount,status,created_at,purpose,amount_minor)
    VALUES (?,?,'month',0,?,'created',?,'plus',9500)
  `).run(invoice.order_id,player.id,invoice.amount,Date.now());
  assert.equal((await event(invoice,'payment.paid',{amount:'100.00'})).data.error,'bad_amount');
  assert.equal((await event(invoice)).status,200);
  assert.equal((await order(player,invoice)).status,'paid');
  assert.equal((await plus(player)).active,true);
});
