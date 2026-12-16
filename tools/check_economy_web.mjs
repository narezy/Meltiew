import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { setTimeout as sleep } from 'node:timers/promises';

function deadline(promise, message, ms = 10000) {
  return Promise.race([promise, new Promise((_, reject) => {
    setTimeout(() => reject(new Error(message)), ms).unref();
  })]);
}

async function startBrowser(profile, artifact, checkoutReturn) {
  const prefs = {
    'network.proxy.type': 1,
    'network.proxy.http': '127.0.0.1',
    'network.proxy.http_port': 9,
    'network.proxy.ssl': '127.0.0.1',
    'network.proxy.ssl_port': 9,
    'network.proxy.no_proxies_on': 'localhost,127.0.0.1',
    'network.trr.mode': 5,
    'network.captive-portal-service.enabled': false,
    'network.connectivity-service.enabled': false,
    'browser.newtabpage.enabled': false,
    'datareporting.healthreport.uploadEnabled': false,
    'toolkit.telemetry.enabled': false,
  };
  mkdirSync(profile);
  writeFileSync(join(profile,'user.js'), Object.entries(prefs).map(([k,v]) => `user_pref(${JSON.stringify(k)}, ${JSON.stringify(v)});`).join('\n'));
  const child = spawn(process.env.FIREFOX || 'firefox', ['--headless', '--new-instance', '--no-remote', '--profile', profile,
    '--remote-debugging-port', '0', 'about:blank'], { env: { ...process.env, MOZ_HEADLESS: '1' } });
  child.stdout.resume();
  let output = '';
  let ws;
  const stop = async () => {
    ws?.close();
    if (child.pid && child.exitCode === null && child.signalCode === null) {
      const ended = once(child, 'close');
      child.kill();
      await deadline(ended, 'Headless Firefox did not exit', 5000);
    }
  };
  try {
    const endpoint = await deadline(new Promise((resolve,reject) => {
      child.once('error',reject);
      child.once('exit',code => reject(new Error(`Firefox exited early (${code}): ${output.slice(-800)}`)));
      child.stderr.setEncoding('utf8');
      child.stderr.on('data', chunk => {
        output = (output + chunk).slice(-6000);
        const address = output.match(/WebDriver BiDi listening on (ws:\/\/127\.0\.0\.1:\d+)/)?.[1];
        if (address) resolve(address + '/session');
      });
    }), 'Firefox did not expose a loopback WebDriver BiDi session', 15000);
    ws = new WebSocket(endpoint);
    await deadline(once(ws, 'open'), 'Firefox debugger did not connect');
    let seq = 0;
    let networkError = null;
    const pending = new Map();
    const send = (method, params = {}) => deadline(new Promise((resolve, reject) => {
      const id = ++seq;
      pending.set(id, { resolve, reject });
      ws.send(JSON.stringify({ id, method, params }));
    }), `${method} timed out`);
    ws.onmessage = ({ data }) => {
      const response = JSON.parse(data);
      if (response.type === 'event' && response.method === 'network.beforeRequestSent' && response.params.isBlocked) {
        const request = response.params.request;
        const redirect = checkoutReturn(request.url);
        const headers = redirect ? [{ name: 'location', value: { type: 'string', value: redirect } }] : [];
        send('network.provideResponse', { request: request.request, statusCode: redirect ? 302 : 403, headers }).catch(error => { networkError = error; });
        return;
      }
      const item = pending.get(response.id);
      if (!item) return;
      pending.delete(response.id);
      if (response.type === 'error') item.reject(new Error(`${response.error}: ${response.message}`));
      else item.resolve(response.result);
    };
    await send('session.new', { capabilities: { alwaysMatch: {} } });
    const [contextInfo] = (await send('browsingContext.getTree')).contexts;
    const context = contextInfo.context;
    await send('session.subscribe', { events: ['network.beforeRequestSent'], contexts: [context] });
    await send('network.addIntercept', { phases: ['beforeRequestSent'], contexts: [context],
      urlPatterns: [{ type: 'pattern', protocol: 'https', hostname: 'pay.rollypay.io' }] });
    return {
      stop,
      navigate: (url) => send('browsingContext.navigate', { context, url, wait: 'complete' }),
      resize: (width,height) => send('browsingContext.setViewport', { context, viewport: { width,height }, devicePixelRatio: 1 }),
      async evaluate(expression) {
        if (networkError) throw networkError;
        const r = await send('script.evaluate', { expression, target: { context }, awaitPromise: true });
        if (r.type === 'exception') throw new Error(r.exceptionDetails.text);
        return r.result.value;
      },
      key: (value) => send('input.performActions', { context, actions: [{ type: 'key', id: 'key',
        actions: [{ type: 'keyDown', value }, { type: 'keyUp', value }] }] }),
      async capture(name) {
        if (!artifact) return;
        const { data } = await send('browsingContext.captureScreenshot', { context, origin: 'viewport' });
        writeFileSync(join(artifact, name + '.png'), Buffer.from(data, 'base64'));
      },
    };
  } catch (e) {
    await stop();
    throw e;
  }
}

async function main() {
  if (process.argv.includes('--help') || process.argv.includes('-h')) {
    console.log('Usage: [FIREFOX=/path/to/firefox] node tools/check_economy_web.mjs [--evidence-dir=/tmp/web-qa]');
    console.log('Run within a loopback-only network namespace. The fixture uses a fresh database and disposable headless browser, with no payment provider or account contacted.');
    return;
  }
  for (const key of Object.keys(process.env)) {
    if (key.startsWith('MELTIEW_') || key.startsWith('ROLLYPAY_') || /^(SMTP_|MAIL_)/.test(key)) delete process.env[key];
  }
  const { startServer } = await import('../server/src/index.js');
  const { createVisitRewards } = await import('../server/src/studio/visit_rewards.js');
  const scratch = mkdtempSync(join(tmpdir(), 'meltiew-economy-web-'));
  const dirArg = process.argv.find((arg) => arg.startsWith('--evidence-dir='));
  const artifact = dirArg ? resolve(dirArg.slice('--evidence-dir='.length)) : '';
  if (artifact) mkdirSync(artifact, { recursive: true });
  const orders = [];
  let server, browser, provider;
  const secret = 'fixture-only-rollypay-secret-never-used-outside-loopback';
  try {
    provider = createServer(async (req, res) => {
      if (req.method !== 'POST' || req.url !== '/api/v1/payments' || req.headers['x-api-key'] !== 'fixture-key') return res.writeHead(400).end();
      const buffers = [];
      for await (const chunk of req) buffers.push(chunk);
      const body = JSON.parse(Buffer.concat(buffers));
      const order = { ...body, payment_id: 'webqa_' + body.order_id };
      orders.push(order);
      res.setHeader('content-type', 'application/json');
      res.end(JSON.stringify({ ...order, pay_url: `https://pay.rollypay.io/pay/${order.payment_id}` }));
    });
    provider.listen(0, '127.0.0.1');
    await once(provider, 'listening');
    server = startServer({ port: 0, host: '127.0.0.1', dbFile: join(scratch, 'test.db'), owner: 'not_the_web_test_user' });
    await once(server.server, 'listening');
    const origin = `http://127.0.0.1:${server.server.address().port}`;
    const api = async (method, path, body, token, expect = 200, extraHeaders = {}) => {
      const headers = { 'content-type': 'application/json', 'x-client': 'web', 'x-lang': 'ru', ...extraHeaders };
      if (token) headers.authorization = `Bearer ${token}`;
      const r = await fetch(origin + path, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
      const value = await r.text();
      assert.equal(r.status, expect, `${method} ${path}: ${value}`);
      return JSON.parse(value);
    };
    const register = (username, display_name) => api('POST', '/api/register', { username, display_name, password: 'economy-browser-fixture', birthdate: '2000-01-01' });
    const maker = await register('webqa_creator', 'Лесной мастер');
    const banker = await register('webqa_treasurer', 'Казначей');
    const other = await register('webqa_visitor', 'Посетитель');
    const make = async (name, community_id) => {
      const { place } = await api('POST', '/api/studio/places', { name, community_id }, maker.token);
      await api('PATCH', '/api/studio/places/' + place.id, { visibility: 'public' }, maker.token);
      return place;
    };
    server.db.prepare('UPDATE users SET orbs = 250 WHERE id = ?').run(maker.user.id);
    const personal = await make('Лесная мастерская');
    const { community: community } = await api('POST', '/api/communities', { name: 'Клуб веб-теста', currency: 'orbs' }, maker.token);
    await api('POST', `/api/communities/${community.id}/join`, undefined, banker.token);
    const { community: roles } = await api('POST', `/api/communities/${community.id}/roles`, { name: 'Treasurer', rank: 75, perms: ['bank'] }, maker.token);
    await api('PATCH', `/api/communities/${community.id}/members/${banker.user.id}`, { role_id: roles.roles.find((r) => r.name === 'Treasurer').id }, maker.token);
    const team = await make('Маяк сообщества', community.id);
    const store = createVisitRewards(server.db);
    for (const world of [personal, team]) {
      for (const u of [maker, banker, other]) assert.equal(store.record(world.id, u.user.id), true);
    }
    await api('POST', '/api/friends/request', { user_id: maker.user.id }, banker.token);
    await api('POST', '/api/friends/accept', { user_id: banker.user.id }, maker.token);
    await api('POST', `/api/dm/${maker.user.id}`, { text: 'Привет из локального теста' }, banker.token);
    const set = server.db.prepare('INSERT OR REPLACE INTO config (key,value) VALUES (?,?)');
    set.run('rollypay_base', `http://127.0.0.1:${provider.address().port}/api/v1`);
    set.run('site_url', origin);
    set.run('rollypay_api_key', 'fixture-key');
    set.run('rollypay_secret', secret);
    set.run('rollypay_plus_enabled', '0');

    browser = await startBrowser(join(scratch, 'firefox'), artifact, (url) => {
      const path = new URL(url).pathname;
      return orders.find((o) => path === '/pay/' + o.payment_id)?.success_redirect_url;
    });
    const see = async (check, label) => {
      for (let i = 0; i < 80; i++) {
        if (await browser.evaluate(check)) return;
        await sleep(70);
      }
      const state = await browser.evaluate(`JSON.stringify({loc: location.pathname, active: document.activeElement?.outerHTML?.slice(0,200), dialog: document.querySelector('dialog')?.outerHTML?.slice(0,300)})`);
      throw new Error('Not observed: ' + label + ' ' + state);
    };
    const use = async (method, sel) => {
      const match = `document.querySelector(${JSON.stringify(sel)})`;
      await see(`Boolean(${match})`, sel);
      await browser.evaluate(`${match}.${method}()`);
    };
    const click = async (sel) => use('click', sel);
    const focus = async (sel) => use('focus', sel);
    const view = (path) => browser.navigate(origin + path);
    const auth = async ({ token }, language = 'ru') => {
      await view('/plus');
      await browser.evaluate(`localStorage.setItem('lang',${JSON.stringify(language)});localStorage.setItem('token',${JSON.stringify(token)});sessionStorage.clear()`);
    };
    const bounds = async (w, h) => {
      await browser.resize(w, h);
      const layout = JSON.parse(await browser.evaluate(`JSON.stringify([innerWidth,innerHeight,document.documentElement.clientWidth,document.documentElement.scrollWidth,
        [...document.querySelectorAll('.plus-plan .btn, .reward-actions .btn, .wallet-chip')].filter(n=>n.getClientRects().length).map(n=>n.getBoundingClientRect().toJSON())])`));
      assert.deepEqual(layout.slice(0, 2), [w, h]);
      assert.ok(layout[3] <= layout[2] + 1, `horizontal overflow at ${w}×${h}: ${layout}`);
      assert.ok(layout[4].every(r => r.left >= 0 && r.right <= layout[2] + 1 && r.height >= 29), `clipped controls at ${w}×${h}`);
    };
    await browser.resize(390, 844);
    await view('/plus');
    await see('document.querySelectorAll("[data-plus-signin]").length === 2', 'guest sign-in options');
    await bounds(320,800);
    await auth(maker);
    await view('/discover');
    await click('.wallet-chip');
    await see('location.pathname === "/plus" && document.querySelectorAll("[data-plus-plan]:disabled").length === 2 && document.querySelector(".plus-today")?.textContent.includes("2 из 2")', 'entry from wallet chip, base allowance, safe checkout state');
    assert.match(await browser.evaluate('document.querySelector(".plus-section").innerText'), /100[\s\u00a0]₽[\s\S]*700[\s\u00a0]₽/);
    await bounds(390,844);
    await browser.capture('meltiew-plus-ru-mobile');
    await bounds(1024,910);
    await browser.capture('meltiew-plus-ru-1024-available-off');
    await bounds(1440,930);
    await click('a[href="/quests"].subtle-link');
    await see('location.pathname === "/quests" && document.querySelector("h1")?.textContent === "Задания"', 'real Orbs destination');

    set.run('rollypay_plus_enabled', '1');
    await view('/plus');
    await see('document.querySelectorAll("[data-plus-plan]:enabled").length === 2', 'loopback-only checkout fixture');
    await focus('[data-plus-plan="month"]');
    await browser.key(' ');
    await see('document.activeElement?.hasAttribute("data-cancel") && document.querySelector("dialog")?.open', 'keyboard checkout with cancel focused');
    await browser.key('\uE00C');
    await see('!document.querySelector("dialog") && document.activeElement?.dataset.plusPlan === "month"', 'Escape and focus restoration');
    assert.equal(orders.length, 0, 'cancellation did not create an order');
    await browser.key('\uE006');
    await browser.key('\uE004');
    await see('document.activeElement?.type === "submit" && document.querySelector("dialog")?.open', 'Tab from cancel to confirmation');
    await browser.key('\uE006');
    await see('location.pathname === "/wallet" && document.querySelector("[data-plus-message]")?.textContent.includes("Ждём подтверждения")', 'browser returned through legacy URL to pending');
    assert.equal(orders.length, 1, 'one synthetic invoice');
    const order = orders[0];
    assert.equal(order.amount, '100.00');
    assert.equal(order.payment_currency, 'RUB');
    assert.match(order.success_redirect_url, /\/wallet\?paid=/);
    const callback = async (status) => {
      const body = { event_type: 'payment.' + status, status, order_id: order.order_id, payment_id: order.payment_id, amount: order.amount, currency: 'RUB' };
      const timestamp = String(Math.floor(Date.now() / 1000));
      const signature = crypto.createHmac('sha256', secret).update(timestamp + '.' + JSON.stringify(body)).digest('hex');
      await api('POST', '/api/payments/rollypay/callback', body, undefined, 200, { 'x-timestamp': timestamp, 'x-signature': signature });
    };
    await callback('paid');
    await see('document.querySelector("[data-plus-message]")?.textContent.includes("Оплата подтверждена") && document.querySelector(".plus-today")?.textContent.includes("12 из 12") && document.querySelector(".me-chip .membership-mark")?.textContent === "M+"',
      'real signed fixture callback activates Plus, adds daily remainder, updates badge');
    assert.match(await browser.evaluate('document.querySelector(".plus-current time")?.dateTime'), /^\d{4}-\d{2}-\d{2}/);
    assert.equal((await api('GET', '/api/me/wallet', undefined, maker.token)).history.filter((r) => r.reason === 'daily_pieces').reduce((n, r) => n + r.delta, 0), 12);
    assert.equal(await browser.evaluate('document.querySelector("[data-plus-check]").getClientRects().length'), 0, 'terminal payment does not show redundant check action');
    await browser.capture('meltiew-plus-ru-1440-confirmed');
    await bounds(390,844);
    await browser.evaluate('window.scrollTo(0, 0)');
    await browser.capture('meltiew-plus-ru-mobile-active');
    const old = 'local_legacy_confirmed';
    server.db.prepare("INSERT INTO payments (id,user_id,pack_id,pieces,amount,status,created_at,paid_at) VALUES (?,?,'retired',11,'9.00','paid',?,?)").run(old, maker.user.id, Date.now(), Date.now());
    await view('/wallet?paid=' + old);
    await see('document.querySelector("[data-plus-message]")?.textContent.includes("Прежняя покупка")', 'legacy confirmed Pieces payload stays distinct');
    await view('/studio');
    await see(`Boolean(document.querySelector('a[href="/place/${personal.id}#visit-rewards"]'))`, 'creator rewards link from Studio listing');
    await click(`a[href="/place/${personal.id}#visit-rewards"]`);
    await see('!document.querySelector("#visit-rewards")?.hidden && document.querySelector("[data-visit-claim]:enabled") && document.activeElement?.id === "visit-rewards"', 'personal reward section via Studio with focus');
    assert.match(await browser.evaluate('document.querySelector(".reward-destination").textContent'), /Личный кошелёк/);
    await bounds(1024,910);
    await browser.capture('visit-rewards-personal-ru-1024');
    const before = (await api('GET', '/api/me/wallet', undefined, maker.token)).wallet.pieces;
    await focus('[data-visit-claim]');
    await browser.key('\uE006');
    await see('document.querySelector("[data-visit-message]")?.textContent.includes("Получено") && document.querySelector("[data-visit-claim]:disabled")', 'keyboard claim personal queue once');
    assert.equal((await api('GET', '/api/me/wallet', undefined, maker.token)).wallet.pieces, before + 1);
    const personalRewards = await api('GET', `/api/studio/places/${personal.id}/visit-rewards`, undefined, maker.token);
    assert.deepEqual(personalRewards.history.map((r)=>r.pieces), [1]);
    assert.deepEqual([personalRewards.unique_visits, personalRewards.claimed_visits, personalRewards.available_pieces, personalRewards.carry_visits], [3,2,0,1]);

    await auth(banker);
    await view('/friends');
    await see('document.querySelector(".user-row .membership-mark")?.textContent === "M+" && !document.querySelector(".me-chip .membership-mark")', 'paid member badge in friends, no unearned member badge');
    await view('/friends/chats');
    await see('document.querySelector(".conv .membership-mark")?.textContent === "M+"', 'paid member badge in chats list');
    await view('/c/' + community.id);
    await click('#cmtabs [data-t="places"]');
    await see(`Boolean(document.querySelector('a[href="/place/${team.id}#visit-rewards"]'))`, 'bank-role member reaches community place rewards');
    await click(`a[href="/place/${team.id}#visit-rewards"]`);
    await see('document.querySelector(".reward-destination")?.textContent.includes("Банк сообщества")', 'bank destination despite no Plus and no build role');
    await bounds(390,844);
    await browser.capture('visit-rewards-community-ru-mobile');
    const ownBalance = (await api('GET','/api/me/wallet',undefined,banker.token)).wallet.pieces;
    await focus('[data-visit-claim]');
    await browser.key(' ');
    await see('document.querySelector("[data-visit-message]")?.textContent.includes("Получено")', 'keyboard community claim');
    const teamRewards = await api('GET', `/api/studio/places/${team.id}/visit-rewards`, undefined, banker.token);
    assert.deepEqual([teamRewards.unique_visits, teamRewards.claimed_visits, teamRewards.available_pieces, teamRewards.carry_visits], [3,2,0,1]);
    assert.equal((await api('GET',`/api/communities/${community.id}/bank`,undefined,banker.token)).bank, 1);
    assert.equal((await api('GET','/api/me/wallet',undefined,banker.token)).wallet.pieces, ownBalance, 'community claim does not pay personal wallet');
    await click('.reward-history summary');
    await browser.evaluate(`(async () => {
      document.querySelector('#visit-rewards').scrollIntoView({ block: 'start' });
      await new Promise(requestAnimationFrame);
      await new Promise(requestAnimationFrame);
    })()`);
    await browser.capture('visit-rewards-community-ru-mobile-credited');

    await callback('refunded');
    await auth(maker);
    await view('/wallet?paid=' + order.order_id);
    await see('document.querySelector("[data-plus-message]")?.textContent.includes("возвращён") && document.querySelector(".plus-today")?.textContent.includes("получено 12 · текущий лимит: 2") && !document.querySelector(".me-chip .membership-mark")',
      'refund removes badge and keeps already-awarded daily Pieces without showing 12 of 2');
    assert.equal((await api('GET','/api/me/wallet',undefined,maker.token)).wallet.pieces, before + 1);
    await auth(other, 'en');
    await view('/place/' + team.id);
    await see('document.querySelector(".detail-title h1")?.textContent.length > 0', 'ordinary player reads place');
    await api('GET', `/api/studio/places/${team.id}/visit-rewards`,undefined,other.token,403);
    assert.ok(await browser.evaluate('document.querySelector("#visit-rewards")?.hidden && !document.querySelector("[data-visit-claim]")'));
    await view('/plus');
    await see('document.querySelector(".plus-today")?.textContent.includes("2 of 2")', 'English Plus and ordinary daily cap');
    await bounds(1440,930);
    await browser.capture('meltiew-plus-en-wide');

    assert.equal(store.record(personal.id, maker.user.id, Date.now() - 86400_000), true, 'synthetic new eligible day gives another pair');
    await auth(maker);
    await view('/place/' + personal.id + '#visit-rewards');
    await see('Boolean(document.querySelector("[data-visit-claim]:enabled"))', 'another fixture claim is available');
    await browser.evaluate(`(() => {
      const actual = window.fetch;
      window.fetch = (input, options) => {
        if (input === ${JSON.stringify('/api/studio/places/' + personal.id + '/visit-rewards/claim')} && options?.method === 'POST') {
          return new Promise(resolve => {
            window.finishOldClaim = () => resolve(Response.json({ destination: 'wallet', wallet: { pieces: 9999, orbs: 9999 }, payout: 1 }));
          });
        }
        return actual(input, options);
      };
    })()`);
    await click('[data-visit-claim]');
    await see('typeof finishOldClaim === "function" && document.querySelector("[data-visit-claim]")?.disabled', 'hold the first account response while switching');
    await browser.evaluate(`(async () => {
      const old = document.querySelector('#visit-rewards');
      state.token = ${JSON.stringify(other.token)};
      state.me = (await api('GET','/api/me')).user;
      await go('/plus');
      finishOldClaim();
      await new Promise(resolve => setTimeout(resolve, 50));
      if (old.isConnected || state.me.wallet.pieces === 9999 || document.querySelector(".wallet-chip")?.textContent.includes("9999")) {
        throw new Error('an old claim response updated the replacement account');
      }
    })()`);
    console.log('PASS: stale claim result cannot update the replacement account or DOM.');
    console.log('PASS: web Plus, keyboard and translated responsive layouts; only a loopback mock order, verified signed callback and daily remainder; legacy payment status; wallet and Orbs; personal and bank-role reward claims and unauthorized hiding; M+ in friends and chats.');
  } finally {
    try { await browser?.stop(); } finally {
      try { await server?.close(); } finally {
        if (provider) {
          provider.closeAllConnections();
          await new Promise(resolve => provider.close(resolve));
        }
        rmSync(scratch, { recursive: true, force: true });
      }
    }
  }
}

main().catch(error => { console.error(error); process.exitCode = 1; });
