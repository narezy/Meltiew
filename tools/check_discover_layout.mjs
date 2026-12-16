import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { setTimeout as wait } from 'node:timers/promises';

function deadline(promise, message, ms = 10000) {
  return Promise.race([promise, new Promise((_, reject) => {
    setTimeout(() => reject(new Error(message)), ms).unref();
  })]);
}

function viewportCases() {
  const cases = new Map();
  const add = (width, height) => cases.set(`${width}x${height}`, [width, height]);
  for (const width of [378, 678, 714, 760, 850, 958, 1000, 1080]) {
    for (const delta of [-1, 0, 1]) add(width + delta, 910);
  }
  for (const width of [320, 390, 609, 768, 900, 1024, 1100, 1280]) add(width, 910);
  for (const height of [560, 699, 700, 701]) add(1024, height);
  return cases.values();
}

function measureLayout() {
  const rect = (el) => {
    if (!el || !el.getClientRects().length) return null;
    const r = el.getBoundingClientRect();
    return { x: r.x, y: r.y, w: r.width, h: r.height };
  };
  const measure = document.createElement('canvas').getContext('2d');
  const textSpace = (el, text, reserved = 0) => {
    const s = getComputedStyle(el);
    measure.font = s.font;
    const insets = parseFloat(s.paddingLeft) + parseFloat(s.paddingRight) +
      parseFloat(s.borderLeftWidth) + parseFloat(s.borderRightWidth);
    return { available: rect(el).w - insets - reserved, required: measure.measureText(text).width };
  };
  const field = document.querySelector('#catalog-query');
  const sort = document.querySelector('#catalog-sort');
  const active = document.querySelector('.catalog-active');
  const tabs = document.querySelector('.browse-tabs');
  const discover = document.querySelector('main[data-view="discover"]');
  const nodes = (selector) => [...document.querySelectorAll(selector)].map(rect).filter(Boolean);
  return JSON.stringify({
    width: innerWidth, height: innerHeight,
    contentWidth: document.documentElement.clientWidth, scrollWidth: document.documentElement.scrollWidth,
    catalogWidth: rect(document.querySelector('.catalog')).w,
    controls: [tabs, field, sort, active].map(rect),
    label: field.placeholder, search: textSpace(field, field.placeholder),
    sort: [...sort.options].map((o) => textSpace(sort, o.label, 14)),
    active: textSpace(active, active.textContent.trim(), rect(active.querySelector('input')).w + parseFloat(getComputedStyle(active).columnGap)),
    tabs: [...tabs.querySelectorAll('a')].map((a) => ({
      label: a.textContent.trim(),
      ...textSpace(a, a.textContent.trim(), rect(a.querySelector('svg')).w + parseFloat(getComputedStyle(a).columnGap)),
    })),
    nav: nodes('#nav .brand, #nav .nav-links > a, #nav .nav-links summary, #nav .nav-right, #tabbar > a, #tabbar summary'),
    footer: nodes('.footer-links a'),
    mobileNav: getComputedStyle(document.querySelector('#tabbar')).display !== 'none',
    headerPadding: parseFloat(getComputedStyle(discover).paddingTop),
    cols: getComputedStyle(document.querySelector('.discover-grid')).gridTemplateColumns.split(' ').map(Number.parseFloat),
  });
}

function assertLayout(m, width, height) {
  const at = `${width}×${height}`;
  const over = (a,b) => Math.min(a.x+a.w,b.x+b.w)-Math.max(a.x,b.x)>1 && Math.min(a.y+a.h,b.y+b.h)-Math.max(a.y,b.y)>1;
  const full = (x) => x.available + 2 >= x.required;
  assert.equal(m.width, width);
  assert.equal(m.height, height);
  assert.ok(m.scrollWidth <= m.contentWidth + 1, `Horizontal overflow at ${at}`);
  for (const group of [m.controls, m.nav, m.footer]) {
    assert.ok(group.every(r => r.x >= -.5 && r.x+r.w <= m.contentWidth+.5), `Clipped layout at ${at}`);
    assert.ok(group.every((a,i) => group.slice(i+1).every(b => !over(a,b))), `Overlapping layout at ${at}`);
  }
  assert.equal(m.label, 'Поиск игроков и плейсов');
  assert.deepEqual(m.tabs.map(x => x.label), ['Обзор', 'Сохранённые', 'Недавние']);
  assert.ok(full(m.search), `Search placeholder clipped at ${at}: ${Math.floor(m.search.available)}px for ${Math.ceil(m.search.required)}px`);
  assert.ok([...m.sort, ...m.tabs, m.active].every(full), `Translated tabs or filters clipped at ${at}`);
  assert.equal(m.mobileNav, width <= 760, `Wrong navigation mode at ${at}`);
  assert.equal(m.footer.length, 6);
  const [tabs, search, sort, active] = m.controls;
  if (m.catalogWidth >= 1040) assert.ok(Math.abs(tabs.y-search.y)<8, `Wide tabs should be inline at ${at}`);
  else assert.ok(search.y >= tabs.y+tabs.h-.5, `Tabs should have their own row at ${at}`);
  if (m.catalogWidth <= 650) assert.ok(sort.y >= search.y+search.h-.5, `Search needs its own row at ${at}`);
  else assert.ok(Math.abs(sort.y-search.y)<4, `Search and sort should share a row at ${at}`);
  if (m.catalogWidth <= 350) assert.ok(active.y >= sort.y+sort.h-.5, `Narrow active filter should wrap at ${at}`);
  else assert.ok(Math.abs(active.y-sort.y)<4, `Sort and active filter should be grouped at ${at}`);
  assert.equal(m.cols.length, m.catalogWidth >= 919 ? 4 : m.catalogWidth >= 453 ? 2 : 1, `Unexpected card balance at ${at}`);
  assert.ok(m.cols.every(x => Math.abs(x-m.cols[0])<1), `Unequal cards at ${at}`);
  assert.equal(m.headerPadding, height <= 700 ? 14 : width <= 760 ? 18 : 28, `Wrong compact spacing at ${at}`);
}

async function startBrowser(profile) {
  const prefs = {
    'network.proxy.type': 1,
    'network.proxy.http': '127.0.0.1',
    'network.proxy.http_port': 9,
    'network.proxy.ssl': '127.0.0.1',
    'network.proxy.ssl_port': 9,
    'network.proxy.no_proxies_on': 'localhost,127.0.0.1',
    'network.trr.mode': 5,
    'app.update.enabled': false,
    'browser.newtabpage.enabled': false,
    'datareporting.healthreport.uploadEnabled': false,
    'toolkit.telemetry.enabled': false,
  };
  mkdirSync(profile);
  writeFileSync(join(profile,'user.js'), Object.entries(prefs).map(([k,v]) => `user_pref(${JSON.stringify(k)}, ${JSON.stringify(v)});`).join('\n'));
  const child = spawn(process.env.FIREFOX || 'firefox', ['--headless', '--new-instance', '--no-remote', '--profile', profile,
    '--remote-debugging-port', '0', 'about:blank'], { env: { ...process.env, MOZ_HEADLESS: '1' } });
  child.stdout.resume();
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
    let output = '';
    const endpoint = await deadline(new Promise((resolve,reject) => {
      child.once('error',reject);
      child.once('exit',code => reject(new Error(`Firefox exited before startup (${code}): ${output.slice(-800)}`)));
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
    const pending = new Map();
    ws.onmessage = ({ data }) => {
      const response = JSON.parse(data);
      const item = pending.get(response.id);
      if (!item) return;
      pending.delete(response.id);
      if (response.type === 'error') item.reject(new Error(`${response.error}: ${response.message}`));
      else item.resolve(response.result);
    };
    const send = (method, params = {}) => deadline(new Promise((resolve, reject) => {
      const id = ++seq;
      pending.set(id, { resolve, reject });
      ws.send(JSON.stringify({ id, method, params }));
    }), `${method} timed out`);
    await send('session.new', { capabilities: { alwaysMatch: {} } });
    const [contextInfo] = (await send('browsingContext.getTree')).contexts;
    const context = contextInfo.context;
    return {
      stop,
      navigate: (url) => send('browsingContext.navigate', { context, url, wait: 'complete' }),
      resize: (width,height) => send('browsingContext.setViewport', { context, viewport: { width,height }, devicePixelRatio: 1 }),
      async evaluate(expression) {
        const r = await send('script.evaluate', { expression, target: { context }, awaitPromise: true });
        if (r.type === 'exception') throw new Error(r.exceptionDetails.text);
        return r.result.value;
      },
      key: (value) => send('input.performActions', { context, actions: [{ type: 'key', id: 'key',
        actions: [{ type: 'keyDown', value }, { type: 'keyUp', value }] }] }),
    };
  } catch (e) {
    await stop();
    throw e;
  }
}

async function main() {
  if (process.argv.includes('--help') || process.argv.includes('-h')) {
    console.log('Usage: [FIREFOX=/path/to/firefox] node tools/check_discover_layout.mjs\n' +
      'Requires Node 22.13+ with the existing server dependencies installed and Firefox with WebDriver BiDi viewport support.\n' +
      'Uses an isolated profile, temporary synthetic database and a loopback-only server. No installs, production calls, or visible windows.');
    return;
  }
  for (const key of Object.keys(process.env)) {
    if (key.startsWith('MELTIEW_') || key.startsWith('ROLLYPAY_')) delete process.env[key];
  }
  const { startServer } = await import('../server/src/index.js');
  const scratch = mkdtempSync(join(tmpdir(), 'meltiew-discover-qa-'));
  let server, browser;
  try {
    server = startServer({ port: 0, host: '127.0.0.1', dbFile: join(scratch, 'test.db'), owner: 'layout_other_owner' });
    await once(server.server, 'listening');
    const origin = `http://127.0.0.1:${server.server.address().port}`;
    const api = async (method, path, body, token) => {
      const headers = { 'content-type': 'application/json', 'x-client': 'web', 'x-lang': 'ru' };
      if (token) headers.authorization = `Bearer ${token}`;
      const r = await fetch(origin+path, { method, headers, body: JSON.stringify(body) });
      assert.ok(r.ok, `${method} ${path}: ${r.status}`);
      return r.json();
    };
    const { token } = await api('POST','/api/register', {
      username: 'layout_qa', display_name: 'Тестовый игрок', password: 'layout-qa-local-only', birthdate: '2000-01-01',
    });
    for (const name of ['Layout Loft', 'Площадь', 'Маяк']) {
      const { place } = await api('POST','/api/studio/places',{ name },token);
      await api('PATCH', `/api/studio/places/${place.id}`, { visibility: 'public' },token);
    }
    browser = await startBrowser(join(scratch,'firefox'));
    await browser.navigate(origin+'/');
    await browser.evaluate(`localStorage.setItem('lang','ru');localStorage.setItem('token',${JSON.stringify(token)})`);
    await browser.navigate(origin+'/discover');
    const until = async (condition, label) => {
      for (let i=0;i<60;i++) {
        if (await browser.evaluate(condition)) return;
        await wait(60);
      }
      throw new Error(`Not observed: ${label}`);
    };
    await until('document.documentElement.lang === "ru" && document.querySelectorAll(".discover-tile").length === 4', 'Russian signed-in Discover with four places');
    let count = 0;
    for (const [width,height] of viewportCases()) {
      await browser.resize(width,height);
      const metrics = JSON.parse(await browser.evaluate(`(${measureLayout.toString()})()`));
      assertLayout(metrics,width,height);
      console.log(`${width}×${height}: ${Math.round(metrics.controls[1].w)}px search, ${metrics.cols.length} cards per full row`);
      count++;
    }
    await browser.resize(1024,910);
    await browser.evaluate('document.querySelector("#catalog-query").focus()');
    await browser.key('\uE004');
    await until('document.activeElement.id === "catalog-sort"', 'Tab from search to sort');
    await browser.key('\uE010');
    await until('document.querySelector("#catalog-sort").value === "liked"', 'keyboard sorting');
    await browser.evaluate('document.querySelector("#catalog-query").focus()');
    for (const char of 'Loft') await browser.key(char);
    await until('document.querySelectorAll(".discover-tile").length === 1 && document.querySelector(".discover-tile h3").textContent === "Layout Loft"', 'typed search');
    for (const [width,height] of [[679,910],[390,910],[1024,699],[1024,910]]) {
      await browser.resize(width,height);
      await until('document.activeElement.id === "catalog-query" && location.search.includes("q=Loft") && location.search.includes("sort=liked") && document.querySelectorAll(".discover-tile").length === 1',
        'search focus, sort, and results survive resizing');
    }
    console.log(`PASS: Russian Discover layout at ${count} viewports and keyboard state through resize.`);
  } finally {
    try { await browser?.stop(); } finally {
      await server?.close();
      rmSync(scratch, { recursive: true, force: true });
    }
  }
}

main().catch(error => { console.error(error); process.exitCode = 1; });
