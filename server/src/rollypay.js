import crypto from 'node:crypto';
import { plusPlan } from './membership.js';

const CALLBACKS = new Map([
  ['payment.created', 'created'],
  ['payment.underpaid', 'processing'],
  ['payment.paid', 'paid'],
  ['payment.expired', 'expired'],
  ['payment.canceled', 'canceled'],
  ['payment.refunded', 'refunded'],
  ['refund_request.completed', 'refunded'],
  ['payment.chargeback', 'chargeback'],
]);
const REVERSED = new Set(['refunded', 'chargeback']);
const CLOSED_UNPAID = new Set(['expired', 'canceled']);
const PROVIDER = 'https://rollypay.io/api/v1';

function rubMinor(value) {
  if (typeof value !== 'string' || !/^[0-9]{1,12}\.[0-9]{2}$/.test(value)) return null;
  const [whole, fraction] = value.split('.').map(Number);
  const minor = whole * 100 + fraction;
  return Number.isSafeInteger(minor) && minor > 0 ? minor : null;
}

function providerId(value) {
  return typeof value === 'string' && /^[A-Za-z0-9_.:-]{1,128}$/.test(value) ? value : '';
}

function loopback(url) {
  return url.protocol === 'http:' && ['127.0.0.1', '[::1]'].includes(url.hostname) && Number(url.port) >= 1024;
}

function endpoint(base) {
  try {
    const url = new URL(base);
    if (url.username || url.password || url.search || url.hash) return null;
    if (url.origin !== 'https://rollypay.io' && !loopback(url)) return null;
    if (url.pathname.replace(/\/+$/, '') !== '/api/v1') return null;
    return url.origin + '/api/v1/payments';
  } catch {
    return null;
  }
}

function checkoutOrigin(site) {
  try {
    const url = new URL(site);
    if (url.username || url.password || url.pathname !== '/' || url.search || url.hash) return null;
    return url.protocol === 'https:' || loopback(url) ? url.origin : null;
  } catch {
    return null;
  }
}

function formUrl(value) {
  try {
    if (typeof value !== 'string' || value.length > 1024) return null;
    const url = new URL(value);
    return url.origin === 'https://pay.rollypay.io' && !url.username && !url.password &&
      url.pathname.startsWith('/pay/') && url.pathname.length > '/pay/'.length ? url.href : null;
  } catch {
    return null;
  }
}

function validSignature(raw, timestamp, signature, secret, now) {
  if ((!Buffer.isBuffer(raw) && typeof raw !== 'string') || !raw.length || !secret) return false;
  if (typeof timestamp !== 'string' || !/^[0-9]{1,15}$/.test(timestamp) || typeof signature !== 'string') return false;
  const n = Number(timestamp);
  if (Math.abs(now / 1000 - (n > 1e12 ? n / 1000 : n)) > 3600) return false;
  const given = signature.replace(/^sha256=/, '').trim();
  const hex = /^[A-Fa-f0-9]{64}$/.test(given);
  if (!hex && !/^[A-Za-z0-9+/]{43}=$/.test(given)) return false;
  const expected = crypto.createHmac('sha256', secret).update(timestamp).update('.').update(raw).digest();
  const actual = Buffer.from(given, hex ? 'hex' : 'base64');
  return actual.length === expected.length && crypto.timingSafeEqual(expected, actual);
}

export function migrateRollyPay(db) {
  const cols = new Set(db.prepare('PRAGMA table_info(payments)').all().map(({ name }) => name));
  if (!cols.has('purpose')) {
    db.exec("ALTER TABLE payments ADD COLUMN purpose TEXT NOT NULL DEFAULT 'pieces' CHECK (purpose IN ('pieces','plus'))");
  }
  if (!cols.has('amount_minor')) db.exec('ALTER TABLE payments ADD COLUMN amount_minor INTEGER');
  db.exec(`
    CREATE INDEX IF NOT EXISTS payments_provider_lookup ON payments(provider_id);
    CREATE INDEX IF NOT EXISTS wallet_log_payment_ref ON wallet_log(user_id, ref)
      WHERE currency = 'pieces' AND reason IN ('purchase', 'refunded', 'chargeback');
  `);
}

export function createRollyPay({ db, tx, HttpError, bad, hub, wallet, change, debitLegacy, membership, log }) {
  const q = {
    config: db.prepare('SELECT value FROM config WHERE key = ?'),
    create: db.prepare(`
      INSERT INTO payments (id, user_id, pack_id, pieces, amount, status, created_at, purpose, amount_minor)
      VALUES (?, ?, ?, 0, ?, 'created', ?, 'plus', ?)
    `),
    one: db.prepare('SELECT * FROM payments WHERE id = ?'),
    conflict: db.prepare('SELECT 1 FROM payments WHERE provider_id = ? AND id != ? LIMIT 1'),
    created: db.prepare('UPDATE payments SET provider_id = ?, pay_url = ? WHERE id = ?'),
    failed: db.prepare("UPDATE payments SET status = 'failed' WHERE id = ? AND status = 'created' AND provider_id IS NULL"),
    transition: db.prepare(`
      UPDATE payments SET status = ?, provider_id = ?, paid_at = CASE WHEN ? > 0 THEN ? ELSE paid_at END
      WHERE id = ?
    `),
    audit: db.prepare(`
      SELECT MAX(reason = 'purchase') AS settled, MAX(reason IN ('refunded', 'chargeback')) AS reversed
      FROM wallet_log WHERE user_id = ? AND ref = ? AND currency = 'pieces'
        AND reason IN ('purchase','refunded','chargeback')
    `),
    recent: db.prepare('SELECT p.*, u.username FROM payments p JOIN users u ON u.id = p.user_id ORDER BY p.created_at DESC LIMIT 100'),
    totals: db.prepare("SELECT COUNT(*) AS n, COALESCE(SUM(CAST(amount AS REAL)), 0) AS rub FROM payments WHERE status = 'paid'"),
  };
  const cfg = (key, env) => q.config.get(key)?.value || process.env[env] || '';
  const config = () => ({
    apiKey: cfg('rollypay_api_key', 'ROLLYPAY_API_KEY'),
    secret: cfg('rollypay_secret', 'ROLLYPAY_SIGNING_SECRET'),
    test: cfg('rollypay_test', 'ROLLYPAY_TEST') === '1',
    base: cfg('rollypay_base', 'ROLLYPAY_BASE') || PROVIDER,
    site: cfg('site_url', 'MELTIEW_SITE') || 'https://meltiew.narez.xyz',
    plusEnabled: cfg('rollypay_plus_enabled', 'ROLLYPAY_PLUS_ENABLED') === '1',
  });
  const ready = (c) => c.plusEnabled && !c.test && !!(c.apiKey && c.secret && endpoint(c.base) && checkoutOrigin(c.site));
  const checkoutEnabled = () => ready(config());

  function checkIdentity(pay, id) {
    if (!id || (pay.provider_id && pay.provider_id !== id) || q.conflict.get(id, pay.id)) {
      throw bad('bad_payment');
    }
  }

  async function createPlus(user, planId) {
    const plan = plusPlan(planId);
    if (!plan) throw bad('bad_plus_plan');
    const c = config();
    if (!ready(c)) throw new HttpError(503, 'payments_off');
    const id = 'mp' + crypto.randomBytes(16).toString('hex');
    const amount = (plan.price_minor / 100).toFixed(2);
    const site = checkoutOrigin(c.site);
    q.create.run(id, user.id, plan.id, amount, Date.now(), plan.price_minor);
    try {
      const response = await fetch(endpoint(c.base), {
        method: 'POST',
        redirect: 'error',
        signal: AbortSignal.timeout(15_000),
        headers: { 'content-type': 'application/json', 'x-api-key': c.apiKey, 'x-nonce': crypto.randomUUID() },
        body: JSON.stringify({
          amount, payment_currency: plan.currency, order_id: id,
          description: plan.id === 'month' ? 'Meltiew+ — 1 month prepaid' : 'Meltiew+ — 1 year prepaid',
          success_redirect_url: site + '/wallet?paid=' + id,
          fail_redirect_url: site + '/wallet?failed=' + id,
        }),
      });
      if (!response.ok) throw new Error('Checkout request was rejected');
      const data = await response.json();
      const url = formUrl(data?.pay_url);
      const provider = providerId(data?.payment_id);
      if (!url || !provider || data.order_id !== id || data.payment_currency !== plan.currency ||
          rubMinor(data.amount) !== plan.price_minor) throw new Error('Unexpected checkout response');
      tx(() => {
        checkIdentity(q.one.get(id), provider);
        q.created.run(provider, url, id);
      });
      return { id, pay_url: url };
    } catch {
      q.failed.run(id);
      log('RollyPay checkout creation or verification failed for ' + id);
      throw new HttpError(502, 'payments_down');
    }
  }

  function callback(req, body) {
    const c = config();
    const now = Date.now();
    if (!validSignature(req.rawBody, req.headers['x-timestamp'], req.headers['x-signature'], c.secret, now)) {
      throw new HttpError(401, 'bad_signature');
    }
    const status = CALLBACKS.get(body?.event_type);
    if (!status || body.status !== status) return { ok: true, ignored: 'event' };
    if (typeof body.order_id !== 'string' || body.order_id.length > 128) return { ok: true, ignored: 'unknown' };
    const modeTest = body.test === true || req.headers['x-test-mode'] === 'true';
    const result = tx(() => {
      const pay = q.one.get(body.order_id);
      if (!pay) return { ignored: 'unknown' };
      const plus = pay.purpose === 'plus';
      if (modeTest && (plus || !c.test)) return { ignored: 'test' };
      const amount = rubMinor(body.amount);
      if (body.currency !== 'RUB' || amount === null || amount !== (pay.amount_minor ?? rubMinor(pay.amount))) {
        throw bad('bad_amount');
      }
      const provider = providerId(body.payment_id);
      checkIdentity(pay, provider);
      const audit = plus ? {} : q.audit.get(pay.user_id, pay.id);
      if (REVERSED.has(pay.status) || audit.reversed) return { ignored: 'reversed' };
      const settled = pay.status === 'paid' || pay.paid_at > 0 || audit.settled;
      const changeStatus = (state, pd = 0) => q.transition.run(state, provider, pd, pd, pay.id);
      if (REVERSED.has(status)) {
        changeStatus(status);
        if (plus) membership.revoke(pay.id, now);
        else if (settled) debitLegacy(pay, status, now);
        return { userId: pay.user_id, notifyPlus: plus, notifyWallet: !plus && settled };
      }
      if (status === 'paid' && !settled) {
        const plan = plus ? plusPlan(pay.pack_id) : null;
        if (plus && !plan) throw bad('bad_payment');
        changeStatus('paid', now);
        if (plan) membership.grant(pay.user_id, pay.id, plan, now);
        else change(pay.user_id, 'pieces', pay.pieces, 'purchase', pay.id);
        return { userId: pay.user_id, notifyPlus: plus, notifyWallet: !plus };
      }
      if (!settled && (CLOSED_UNPAID.has(status) || (status === 'processing' && pay.status === 'created'))) {
        changeStatus(status);
      }
      return {};
    });
    try {
      if (result.notifyPlus) hub.notifyMeltiewPlus?.(result.userId);
      if (result.notifyWallet) hub.notifyWallet?.(result.userId, wallet(result.userId));
    } catch {
      log('RollyPay status committed; live notification failed');
    }
    return result.ignored ? { ok: true, ignored: result.ignored } : { ok: true };
  }

  function status(userId, id) {
    const p = q.one.get(id);
    if (!p || p.user_id !== userId) throw new HttpError(404, 'not_found');
    return {
      id: p.id, status: p.status, purpose: p.purpose, pieces: p.pieces, amount: p.amount, wallet: wallet(userId),
      ...(p.purpose === 'plus' ? { plan: p.pack_id } : {}),
    };
  }

  return { checkoutEnabled, createPlus, callback, status, config, recent: () => q.recent.all(), totals: () => q.totals.get() };
}
