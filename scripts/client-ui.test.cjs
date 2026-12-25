const assert = require('node:assert/strict');
const path = require('node:path');
const fs = require('node:fs');
const { pathToFileURL } = require('node:url');
const { chromium } = require('playwright');

(async () => {
  const browser = await chromium.launch({
    executablePath: process.env.CHROME_PATH || (process.platform === 'darwin' &&
      fs.existsSync('/Applications/Google Chrome.app/Contents/MacOS/Google Chrome')
      ? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome' : undefined),
    headless: true,
  });
  try {
    const page = await browser.newPage({ viewport: { width: 1024, height: 760 } });
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    await page.addInitScript(() => {
      window.nativeMessages = [];
      window.webkit = { messageHandlers: { tunnelOne: { postMessage: message => window.nativeMessages.push(message) } } };
    });
    await page.goto(pathToFileURL(path.resolve('Sources/WireGuardApp/Resources/TunnelOneUI/index.html')).href);
    const tunnel = {
      id: 'home', name: 'macmini152-client', status: 'inactive', statusLabel: '未连接',
      proxyEnabled: true, safetyMode: true, proxySource: '自动沿用系统代理',
      address: '10.8.0.2/24', dns: '114.114.114.114, 1.1.1.1',
      endpoint: 'vpn.example.com:51820', allowedIPs: '0.0.0.0/0',
      publicKey: 'UI_TEST_PUBLIC_KEY', mtu: '1420', peers: [],
      onDemandEnabled: false, onDemandDescription: '未配置',
    };
    const data = { tunnels: [tunnel], logs: [], message: '', version: require('../package.json').version, saving: false,
      systemProxySummary: 'HTTPS 127.0.0.1:7897 · SOCKS 127.0.0.1:1080' };
    const update = () => page.evaluate(value => window.TunnelOne.update(value), data);
    await update();
    assert.equal(await page.locator('.to-brand img').evaluate(img => img.naturalWidth > 0), true);
    assert.match(await page.locator('main').innerText(), /HTTPS 127.0.0.1:7897/);
    assert.equal(await page.getByRole('switch').getAttribute('aria-label'), '连接时沿用系统代理');
    assert.equal(await page.locator('.to-sidebar').evaluate(el => el.getBoundingClientRect().width), 208);
    await page.getByRole('button', { name: '开启', exact: true }).click();
    assert.equal((await page.evaluate(() => window.nativeMessages)).at(-1).action, 'connect');
    // Clicking a native action must never simulate a successful connection.
    await page.waitForTimeout(300);
    assert.equal(await page.locator('.to-status-title').innerText(), '隧道未连接');
    assert.equal(await page.locator('.to-metrics').count(), 0);
    await page.getByRole('switch').uncheck();
    assert.deepEqual((await page.evaluate(() => window.nativeMessages)).at(-1), { action: 'proxy-toggle', id: 'home', value: false });

    tunnel.status = 'activating'; tunnel.statusLabel = '正在连接';
    tunnel.report = { time: 'fixture', stage: '同步隧道代理', result: 'checking', checks: [] };
    await update();
    assert.match(await page.locator('.to-status-detail').innerText(), /同步隧道代理/);
    assert.equal(await page.getByRole('switch').isDisabled(), true);
    assert.equal(await page.getByText('国内直连与国外代理检查均通过。').count(), 0);

    tunnel.status = 'active'; tunnel.statusLabel = '已连接';
    tunnel.report.stage = '检查国内直连与国外代理';
    await update();
    assert.equal(await page.locator('.to-status-title').innerText(), '正在验证连接');
    assert.match(await page.locator('.to-status-detail').innerText(), /检查国内直连与国外代理/);
    assert.equal(await page.getByText('国内直连与国外代理检查均通过。').count(), 0);
    tunnel.report = { time: 'fixture', stage: '连通性检查完成', result: 'connected-and-checked', checks: [
      { name: '国内直连', ok: true, http: '200' }, { name: '国外代理', ok: true, http: '204' }
    ] };
    await update();
    assert.equal(await page.locator('.to-status-title').innerText(), '隧道与代理已连接');
    assert.equal(await page.getByText('通过 · HTTP 204').count(), 1);
    assert.equal(await page.locator('.to-metrics dd').first().innerText(), '—');
    fs.mkdirSync('build/ui-qa', { recursive: true });
    await page.screenshot({ path: 'build/ui-qa/client-connected.png' });

    const stable = await page.evaluate(value => {
      const control = document.querySelector('[data-action="connect"]');
      const sidebarIcon = document.querySelector('.to-tunnel svg');
      const statusIcon = document.querySelector('.to-status-icon svg');
      control.focus();
      for (let i = 1; i <= 100; i++) {
        value.tunnels[0].rx = i + ' MB';
        window.TunnelOne.update(value);
      }
      return document.activeElement === control && sidebarIcon.isConnected && statusIcon.isConnected;
    }, data);
    assert.equal(stable, true);
    assert.equal(await page.locator('.to-metrics dd').first().innerText(), '100 MB');
    assert.equal(await page.locator('.to-connection-flow').count(), 1);

    tunnel.report = { time: 'fixture-no-proxy', stage: 'WireGuard 已连接，未启用系统代理',
      result: 'connected-without-proxy', proxyApplied: false, proxySummary: '未启用系统代理', checks: [] };
    await update();
    assert.equal(await page.locator('.to-status-title').innerText(), 'WireGuard 已连接');
    assert.match(await page.locator('.to-status-detail').innerText(), /未启用系统代理/);
    assert.equal(await page.getByText('隧道与代理已连接').count(), 0);

    assert.equal(await page.locator('.to-connection-flow').count(), 0);
    tunnel.proxyEnabled = false;
    await update();
    assert.equal(await page.locator('.to-status-title').innerText(), 'WireGuard 已连接');
    assert.equal(await page.getByText('国内直连与国外代理检查均通过。').count(), 0);
    tunnel.proxyEnabled = true;
    tunnel.status = 'inactive'; tunnel.statusLabel = '未连接';
    tunnel.report = { time: 'fixture', stage: '已自动断开本次 WireGuard，保留原有系统代理',
      result: 'failed', reason: '国外代理连通检查失败', checks: [
        { name: 'WireGuard 握手', ok: true, http: '', detail: '默认路由节点已握手' },
        { name: '隧道双向通信', ok: false, http: '', detail: '已发送 32000 B，已接收 0 B' },
        { name: '国内直连', ok: true, http: '200' },
        { name: '国外代理', ok: false, http: '000', exitCode: 7, detail: 'curl: (7) Failed to connect' }
      ] };
    await update();
    assert.equal(await page.locator('.to-status-title').innerText(), '安全启动未完成');
    assert.equal(await page.getByText('隧道与代理已连接').count(), 0);
    for (const width of [1024, 390]) {
      await page.setViewportSize({width, height: 760});
      await page.getByText('已发送 32000 B，已接收 0 B').waitFor();
      assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
      await page.screenshot({path: 'build/diagnosis-' + width + '.png'});
    }
    await page.getByRole('button', {name:'再次尝试连接'}).click();
    assert.equal(await page.evaluate(() => window.nativeMessages.at(-1).action), 'connect');
    await page.setViewportSize({width:1024, height:760});
    assert.equal(await page.getByText('失败 · 未收到 HTTP 响应').count(), 1);
    assert.match(await page.locator('.to-footnote').allTextContents().then(values => values.join(' ')), /Failed to connect.*curl 7/);
    await page.getByRole('button', { name: '连接日志', exact: true }).click();
    assert.match(await page.locator('.to-table').innerText(), /尚无运行记录/);
    await page.getByRole('button', { name: '代理配置', exact: true }).click();
    assert.equal(await page.getByText('内置代理', { exact: true }).count(), 0);
    assert.equal(await page.locator('.to-nav-item.active').innerText(), '代理配置');
    assert.match(await page.locator('main').innerText(), /PAC.*绕过规则/);
    assert.equal(await page.getByText('Clash Party').count(), 0);

    await page.getByRole('button', { name: '设置', exact: true }).click();
    await page.getByRole('button', { name: '检查更新' }).click();
    assert.equal(await page.evaluate(() => window.nativeMessages.at(-1).action), 'check-updates');
    data.checkingForUpdates = true;
    await update();
    assert.ok(await page.getByRole('button', { name: '检查中…' }).isDisabled());
    data.checkingForUpdates = false;
    await update();
    await page.screenshot({ path: 'build/ui-qa/settings.png' });
    await page.emulateMedia({ colorScheme: 'dark', reducedMotion: 'reduce' });
    for (const width of [390, 320]) {
      await page.setViewportSize({width, height: 844});
      const check = page.getByRole('button', { name: '检查更新' });
      await check.scrollIntoViewIfNeeded();
      assert.ok(await check.isEnabled());
      assert.ok(await page.locator('main').evaluate(el => el.scrollWidth <= el.clientWidth));
      await page.screenshot({path: `build/ui-qa/settings-${width}.png`});
    }
    await page.locator('[data-tunnel]').first().click();
    await page.getByRole('button', {name: '重新连接'}).click();
    assert.equal(await page.evaluate(() => window.nativeMessages.at(-1).action), 'connect');
    tunnel.name = '<img src=x onerror="window.injected=true">';
    await update();
    assert.equal(await page.evaluate(() => window.injected), undefined);
    assert.deepEqual(errors, []);
    console.log('Client UI: native actions, real progress/results, rollback, missing telemetry and HTML escaping passed.');
  } finally { await browser.close(); }
})().catch(error => { console.error(error); process.exitCode = 1; });
