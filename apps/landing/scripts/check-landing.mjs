import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { extname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { test } from 'node:test';
import { createRequire } from 'node:module';
const { chromium, firefox, webkit } = createRequire(import.meta.url)('playwright');

const site = 'http://landing.test';
const root = new URL('../', import.meta.url);
const landingUrl = site + '/?lang=en&plat=ios#beta';
const mime = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.woff2': 'font/woff2',
};

async function landingContext(browser, options) {
  const context = await browser.newContext(options);
  context.setDefaultTimeout(5000);
  await context.route('**/*', async (route) => {
    const url = new URL(route.request().url());
    if (url.origin !== site) return route.abort();
    const file = new URL(url.pathname === '/' ? 'index.html' : '.' + url.pathname, root);
    const type = mime[extname(url.pathname === '/' ? 'index.html' : url.pathname)];
    if (!type || !file.href.startsWith(root.href)) return route.abort();
    if (url.pathname === '/') {
      const response = await fetch((process.env.LANDING_BASE_URL || 'http://127.0.0.1:4176') + url.pathname + url.search);
      return route.fulfill({contentType:'text/html; charset=utf-8',body:await response.text()});
    }
    return route.fulfill({ contentType: type, path: fileURLToPath(file) });
  });
  return context;
}

const engines = {
  chrome: () => chromium.launch({ channel: 'chrome' }),
  firefox: () => firefox.launch(),
  webkit: () => webkit.launch(),
};
const engine = process.env.LANDING_BROWSER || 'chrome';
const launch = engines[engine];
assert.ok(launch, 'LANDING_BROWSER must be chrome, firefox, or webkit');

test(`${engine} reserves the final mobile hero CTA layout before home.js runs`, async (t) => {
  const browser = await launch();
  t.after(() => browser.close());
  const context = await landingContext(browser, {
    viewport: { width: 412, height: 823 }, isMobile: true,
    userAgent: 'Mozilla/5.0 (Linux; Android 11) AppleWebKit/537.36 Chrome/136.0.0.0 Mobile Safari/537.36',
  });
  await context.route('**/home.js', route => route.abort());
  const page = await context.newPage();
  await page.goto(site + '/');
  assert.equal(await page.locator('html').getAttribute('data-platform'), 'android');
  assert.equal(await page.locator('.hero-cta').evaluate(el => el.getBoundingClientRect().height), 52);
});

test(`${engine} loads and shapes the landing fonts`, async (t) => {
  const browser = await launch();
  t.after(() => browser.close());
  const context = await landingContext(browser);
  const page = await context.newPage();
  const fontErrors = [];
  page.on('console', (message) => {
    if (/OTS parsing error|Failed to decode downloaded font|downloadable font.*(?:rejected|error)/i.test(message.text())) {
      fontErrors.push(message.text());
    }
  });
  await page.goto(landingUrl);

  assert.match(await page.locator('body').evaluate(el => getComputedStyle(el).fontFamily), /Be Vietnam Pro/, 'Body must inherit the app body font');
  const faces = [
    { family: 'Space Grotesk', weight: 700 },
    { family: 'Be Vietnam Pro', weight: 400 },
    { family: 'Be Vietnam Pro', weight: 600 },
  ];
  for (const { family, weight } of faces) {
    const font = `${weight} 72px "${family}"`;
    const results = await page.evaluate(async ({ font, family }) => {
      const vietnamese = 'Nguyễn Thị Ánh · Sài Gòn · ặ ẫ ữ ỡ ậ · ệ ữ ấ ễ ặ ộ ỳ ỵ';
      const loaded = await document.fonts.load(font, vietnamese + ' 35mm film roll fl');
      const specimen = document.createElement('span');
      specimen.style.cssText = 'position:absolute; display:inline-block; white-space:pre; letter-spacing:normal';
      specimen.style.font = font;
      specimen.lang = 'vi';
      document.body.append(specimen);
      function width(text, ligatures) {
        specimen.textContent = text;
        specimen.style.fontFeatureSettings = ligatures ? '"liga" 1' : '"liga" 0';
        return specimen.getBoundingClientRect().width;
      }
      const film = width('35mm film roll', true);
      const measures = {
        loaded: loaded.some((face) => face.family.replace(/["']/g, '') === family && face.status === 'loaded'),
        vietnameseDelta: Math.abs(width(vietnamese, true) - width(vietnamese.normalize('NFD'), true)),
        film,
        separatedFilm: width('35mm film roll', false),
        unicodeFilm: width('35mm \uFB01lm roll', true),
        fl: width('fl', true),
        unicodeFl: width('\uFB02', true),
      };
      specimen.remove();
      return measures;
    }, { font, family });
    assert.ok(results.loaded, `${font} was not loaded`);
    assert.ok(results.vietnameseDelta < 1, `${font} shapes decomposed Vietnamese differently`);
    if (family === 'Be Vietnam Pro') {
      assert.ok(Math.abs(results.film - results.separatedFilm) > 0.1, `${font} did not substitute fi in film`);
      assert.ok(Math.abs(results.film - results.unicodeFilm) < 1, `${font} did not render the fi ligature glyph`);
      assert.ok(Math.abs(results.fl - results.unicodeFl) < 1, `${font} did not render the fl ligature glyph`);
    }
  }
  assert.deepEqual(fontErrors, []);
});

test(`${engine} shows waitlist help with JavaScript disabled or home.js unavailable`, async (t) => {
  const browser = await launch();
  t.after(() => browser.close());
  for (const javaScriptEnabled of [false, true]) {
    const context = await landingContext(browser, { javaScriptEnabled });
    try {
      if (javaScriptEnabled) await context.route('**/home.js', (route) => route.abort());
      const page = await context.newPage();
      await page.goto(landingUrl);
      assert.equal(await page.locator('#beta-form').getAttribute('method'), 'post');
      assert.equal(await page.locator('#email').isVisible(), false);
      assert.equal(await page.locator('#beta-waitlist-help').isVisible(), true);
      assert.equal(page.url(), landingUrl);
    } finally {
      await context.close();
    }
  }
});

test(`${engine} submits JSON and shows failures and enrollment independently of mail`, async (t) => {
  const browser = await launch();
  t.after(() => browser.close());
  const context = await landingContext(browser);
  const html = await readFile(new URL('index.html', root), 'utf8');
  const endpoint = html.match(/name="ourney-waitlist-endpoint" content="([^"]+)"/)[1];
  const requests = [];
  let status = 500;
  await context.route(endpoint, async (route) => {
    const request = route.request();
    if (request.method() !== 'OPTIONS') {
      requests.push({ method: request.method(), url: request.url(), body: request.postDataJSON(),
        contentType: request.headers()['content-type'] });
    }
    await route.fulfill({
      status: request.method() === 'OPTIONS' ? 204 : status,
      headers: {
        'access-control-allow-origin': site,
        'access-control-allow-methods': 'POST, OPTIONS',
        'access-control-allow-headers': 'content-type',
      },
      body: request.method() === 'OPTIONS' ? undefined : JSON.stringify(
        status === 200 ? { ok: true, mailSent: false } : { error: 'internal' },
      ),
      contentType: 'application/json',
    });
  });
  const page = await context.newPage();
  await page.goto(landingUrl);
  const email = page.getByRole('textbox', { name: 'Email' });
  const submit = page.getByRole('button', { name: 'Notify me when iOS is ready' });
  const statusMessage = page.locator('#form-msg');
  await email.fill('reader@example.test');
  await submit.click();
  await statusMessage.getByText('Couldn’t send that. Please try again in a few minutes.').waitFor();
  assert.equal(await email.inputValue(), 'reader@example.test');
  status = 200;
  await submit.click();
  await statusMessage.getByText('You’re on the iOS beta waitlist!', { exact: true }).waitFor();
  assert.equal(await email.inputValue(), '');
  assert.equal(page.url(), landingUrl);
  assert.deepEqual(requests, Array(2).fill({
    method: 'POST',
    url: endpoint,
    contentType: 'application/json',
    body: { email: 'reader@example.test', lang: 'en', platforms: ['ios'], source: 'landing', website: '' },
  }));
});

test(`${engine} preserves a newer waitlist address while an earlier submission completes`, async (t) => {
  const browser = await launch();
  t.after(() => browser.close());
  const context = await landingContext(browser, { viewport: { width: 320, height: 740 } });
  const page = await context.newPage();
  await page.goto(landingUrl);
  const endpoint = await page.locator('meta[name="ourney-waitlist-endpoint"]').getAttribute('content');
  const email = page.locator('#email');
  const submit = page.locator('#beta-form button[type="submit"]');
  const original = 'a'.repeat(60) + '@example.test';
  const correction = 'corrected@example.test';
  const sent = [];
  for (const status of [400, 200]) {
    let release;
    const gate = new Promise(resolve => { release = resolve; });
    await page.route(endpoint, async route => {
      sent.push(route.request().postDataJSON().email);
      await gate;
      await route.fulfill({ status, json: status === 200 ? { ok: true } : { error: 'invalid_email' } });
    }, { times: 1 });
    await email.fill(original);
    const requested = page.waitForRequest(request => request.url() === endpoint && request.method() === 'POST');
    await submit.click();
    await requested;
    try {
      await email.fill(correction);
    } finally {
      release();
    }
    const result = status === 200 ? 'You’re on the iOS beta waitlist!' : 'That email doesn’t look right, please check and try again.';
    await page.locator('#form-msg').getByText(result, { exact: false }).waitFor();
    assert.equal(await email.inputValue(), correction);
    assert.notEqual(await email.getAttribute('aria-invalid'), 'true');
    assert.ok((await page.locator('#form-msg').innerText()).includes(original));
    assert.ok(await page.locator('#form-msg').evaluate(el => el.scrollWidth <= el.clientWidth));
    assert.equal(await page.locator('#beta-follow').isVisible(), false);
  }
  await page.route(endpoint, route => {
    sent.push(route.request().postDataJSON().email);
    return route.fulfill({ json: { ok: true } });
  }, { times: 1 });
  await submit.click();
  await page.locator('#form-msg').getByText('You’re on the iOS beta waitlist!', { exact: true }).waitFor();
  assert.equal(await email.inputValue(), '');
  assert.deepEqual(sent, [original, original, correction]);
});


test(`${engine} recovers a stalled waitlist submission and permits an explicit retry`, async (t) => {
  const browser = await launch();
  t.after(() => browser.close());
  const context = await landingContext(browser);
  const page = await context.newPage();
  await page.goto(landingUrl);
  const endpoint = await page.locator('meta[name="ourney-waitlist-endpoint"]').getAttribute('content');
  const email = page.locator('#email');
  const submit = page.locator('#beta-form button[type="submit"]');
  const sent = [];
  let finishFirst;
  const first = new Promise(resolve => { finishFirst = resolve; });
  await page.route(endpoint, async route => {
    sent.push(route.request().postDataJSON().email);
    if (sent.length === 1) await first;
    await route.fulfill({ json: { ok: true } }).catch(() => {});
  });

  await page.clock.install();
  await email.fill('first@example.test');
  const pending = page.waitForRequest(req => req.url() === endpoint && req.method() === 'POST');
  await submit.click();
  await pending;
  try {
    await email.fill('updated@example.test');
    await page.clock.fastForward(60000);
    await page.waitForFunction(() => !document.querySelector('#beta-form button').disabled, null, { timeout: 1500 });
    assert.equal(await email.inputValue(), 'updated@example.test');
    assert.equal(await page.locator('#beta-form').getAttribute('aria-busy'), null);
    await page.locator('#form-msg').getByText(/first@example\.test/).waitFor();
    assert.deepEqual(sent, ['first@example.test']);
    await submit.click();
    await page.locator('#form-msg').getByText('You’re on the iOS beta waitlist!', { exact: true }).waitFor();
    assert.deepEqual(sent, ['first@example.test', 'updated@example.test']);
  } finally {
    finishFirst();
  }
  assert.equal(await email.inputValue(), '');
});

test(`${engine} keeps the waitlist email field single-line in both responsive themes`, async (t) => {
  const browser = await launch();
  t.after(() => browser.close());
  for (const width of [390, 1440]) {
    for (const colorScheme of ['light', 'dark']) {
      const context = await landingContext(browser, {
        viewport: { width, height: 844 }, colorScheme, reducedMotion: 'reduce',
      });
      try {
        const page = await context.newPage();
        await page.goto(landingUrl);
        await page.locator('#email').waitFor({ state: 'visible' });
        const field = await page.locator('#email').evaluate((el) => {
          const style = getComputedStyle(el);
          return {
            height: el.getBoundingClientRect().height,
            flexGrow: style.flexGrow, flexBasis: style.flexBasis,
            borderWidth: style.borderTopWidth, borderStyle: style.borderTopStyle,
            radius: style.borderTopLeftRadius, background: style.backgroundColor,
          };
        });
        assert.equal(field.height, 52, `${width}/${colorScheme}: single-line height`);
        assert.equal(field.flexGrow, '0');
        assert.equal(field.flexBasis, 'auto');
        assert.equal(field.borderWidth, '2px');
        assert.equal(field.borderStyle, 'solid');
        assert.equal(field.radius, '16px');
        assert.equal(field.background, colorScheme === 'dark' ? 'rgb(37, 34, 30)' : 'rgb(255, 255, 255)');
        assert.match(await page.locator('#hcc-title').innerText(), /Saigon eats/);
      } finally {
        await context.close();
      }
    }
  }
});

test('first journey matches the rendered language before and after hydration', async (t) => {
  const browser = await launch();
  t.after(() => browser.close());
  for (const [lang, expected] of [
    ['en', ['Squad','Learn English','Study photos along your path.','3 palettes','With friends']],
    ['vi', ['Rủ rê','Học tiếng Anh','Ảnh buổi học nối thành lộ trình.','3 bảng màu','Cùng nhóm']],
  ]) {
    for (const javaScriptEnabled of [false, true]) {
      const context = await landingContext(browser, {javaScriptEnabled});
      const page = await context.newPage();
      await page.goto(site + '/?lang=' + lang);
      assert.match(await page.locator('#j-img').getAttribute('alt'), lang === 'en' ? /Learn English layout/ : /giao diện Học tiếng Anh/);
      assert.deepEqual(await page.locator('#j-kind,#j-title,#j-desc,#j-chips .j-chip').allTextContents(), expected);
      await context.close();
    }
  }
});

test(`${engine} zooms the selected layout while its screenshot is still loading`, async (t) => {
  const browser = await launch();
  t.after(() => browser.close());
  for (const [lang, motion, theme] of [['vi', 'no-preference', 'light'], ['en', 'reduce', 'dark']]) {
    const context = await landingContext(browser, {
      viewport: {width: 390, height: 800}, reducedMotion: motion, colorScheme: theme,
    });
    const {promise: release, resolve: finishLoading} = Promise.withResolvers();
    const file = name => `/assets/screens-v3/${name}${theme === 'dark' ? '-dark' : ''}.webp`;
    const expected = file('j-run');
    try {
      await context.route('**/assets/screens-v3/*.webp', async route => {
        const path = new URL(route.request().url()).pathname;
        if (path === expected) await release;
        await route.fulfill({contentType: 'image/webp', path: fileURLToPath(new URL('.' + path, root))});
      });
      const page = await context.newPage();
      await page.goto(site + '/?lang=' + lang, {waitUntil: 'domcontentloaded'});
      await page.locator('#tab-squad').focus();
      const screenshot = page.locator('#j-img');
      await screenshot.scrollIntoViewIfNeeded();
      await screenshot.evaluate(img => img.decode());
      await page.locator('#tab-squad').press('ArrowRight');
      assert.equal(await page.locator('#tab-flexer').getAttribute('aria-selected'), 'true');
      await page.locator('#phone-j .screen-zoom-trigger').click();
      const zoom = page.getByRole('dialog').getByRole('img');
      await zoom.waitFor({state: 'attached'});
      finishLoading();
      await zoom.evaluate(img => img.decode());
      assert.equal(await zoom.evaluate(img => new URL(img.currentSrc).pathname), expected);
      assert.match(await zoom.getAttribute('alt'), lang === 'vi' ? /Chạy sáng/ : /Morning run/);
      await page.keyboard.press('Escape');
      await page.locator('#phone-j .screen-zoom-trigger:focus').waitFor();
    } finally {
      finishLoading();
      await context.close();
    }
  }
});

test(`${engine} keeps a reopened preview intact when the prior close event arrives`, async (t) => {
  const browser = await launch();
  t.after(() => browser.close());
  const context = await landingContext(browser, {
    viewport: { width: 390, height: 800 }, reducedMotion: 'reduce', colorScheme: 'light',
  });
  const journeyImage = '/assets/screens-v3/j-ielts.webp';
  const squadPoster = '/assets/loops/loop-4.v2-poster.webp';
  for (const asset of [journeyImage, squadPoster]) {
    await context.route(site + asset, route => route.fulfill({
      contentType: 'image/webp', path: fileURLToPath(new URL('.' + asset, root)),
    }));
  }
  const page = await context.newPage();
  await page.goto(site + '/?lang=en');
  const journeyTrigger = page.locator('#phone-j .screen-zoom-trigger');
  const squadTrigger = page.locator('#squad .screen-zoom-trigger');
  await journeyTrigger.scrollIntoViewIfNeeded();
  await journeyTrigger.focus();
  const before = await page.evaluate(() => {
    document.body.style.setProperty('--sample', '1');
    return { y: window.scrollY, body: document.body.getAttribute('style'), behavior: document.documentElement.style.scrollBehavior };
  });
  assert.ok(before.y > 0);
  await page.keyboard.press('Enter');
  const dialog = page.getByRole('dialog');
  const preview = dialog.getByRole('img');
  const decodedSource = () => preview.evaluate(async img => {
    await img.decode();
    return new URL(img.currentSrc).pathname;
  });
  assert.equal(await decodedSource(), journeyImage);
  // #483: close() removes open synchronously but queues the close event.
  await squadTrigger.evaluate(button => {
    const modal = document.querySelector('dialog.screen-zoom');
    const closed = new Promise(resolve => modal.addEventListener('close', () => resolve(), { once: true }));
    modal.querySelector('.screen-zoom-close').click();
    button.click();
    return closed;
  });
  assert.equal(await dialog.isVisible(), true);
  assert.equal(await preview.count(), 1);
  assert.equal(await decodedSource(), squadPoster);
  assert.equal(await preview.getAttribute('alt'), "The 'Saturday morning' group adds photos and reactions");
  assert.equal(await dialog.evaluate(el => el.contains(document.activeElement)), true);
  await page.keyboard.press('Escape');
  await page.locator('.screen-zoom-media > *').waitFor({ state: 'detached' });
  assert.equal(await squadTrigger.evaluate(button => button === document.activeElement), true);
  assert.deepEqual(await page.evaluate(() => ({
    y: window.scrollY, body: document.body.getAttribute('style'), behavior: document.documentElement.style.scrollBehavior,
  })), before);
});

test('invite copy reports the browser result and offers a selected code on failure', async (t) => {
  const browser = await launch();
  t.after(() => browser.close());
  const context = await landingContext(browser);
  const page = await context.newPage();
  await page.route(site + '/j/ABCD1234*', route => route.fulfill({contentType:'text/html', path:fileURLToPath(new URL('j.html', root))}));
  await page.goto(site + '/j/ABCD1234?lang=en');
  for (const mode of ['denied', 'fallback-false', 'fallback-true', 'allowed']) {
    await page.evaluate(mode => {
      Object.defineProperty(navigator, 'clipboard', { configurable:true, value:mode.startsWith('fallback') ? undefined : {
        async writeText() { if (mode === 'denied') throw new Error('denied'); }
      }});
      document.execCommand = () => mode === 'fallback-true';
    }, mode);
    await page.locator('#copy-code-btn').click();
    const live = page.locator('#copy-live-msg');
    if (mode === 'denied' || mode === 'fallback-false') {
      await live.filter({hasText:'manually'}).waitFor({state:'visible'});
      assert.equal(await page.locator('#manual-copy-code').evaluate(el => el.value.slice(el.selectionStart, el.selectionEnd)), 'ABCD1234');
    } else {
      assert.equal(await live.textContent(), 'Code copied: ABCD1234');
      assert.equal(await page.locator('#manual-copy-code').isVisible(), false);
    }
  }
});

test('language control retains its visible labels and names its destination', async (t) => {
  const browser = await launch();
  t.after(() => browser.close());
  const context = await landingContext(browser);
  const page = await context.newPage();
  for (const route of ['/support.html', '/privacy.html', '/terms.html', '/j.html', '/f.html', '/p.html']) {
    await page.goto(site + route + '?lang=vi');
    const toggle = page.locator('#lang-toggle');
    assert.match(await toggle.getAttribute('aria-label'), /VI.*EN.*tiếng Anh/);
    await toggle.focus();
    await page.keyboard.press('Enter');
    await page.getByRole('button', { name: /VI.*EN.*Vietnamese/ }).waitFor();
  }
});

test('people who uninstalled Ourney can request deletion in either language', async (t) => {
  const browser = await launch();
  t.after(() => browser.close());
  const context = await landingContext(browser);
  const page = await context.newPage();
  await page.route(site + '/support?*', route => route.fulfill({
    contentType: 'text/html; charset=utf-8', path: fileURLToPath(new URL('support.html', root)),
  }));
  for (const [lang, id, subject] of [
    ['vi', 'vi-xoa', 'Ourney - Yêu cầu xóa tài khoản'],
    ['en', 'en-delete', 'Ourney - Account deletion request'],
  ]) {
    await page.goto(site + '/privacy.html?lang=' + lang);
    await page.locator('a[href="/support?lang=' + lang + '#' + id + '"]').click();
    const section = page.locator('#' + id);
    await section.waitFor({state:'visible'});
    const action = new URL(await section.locator('a[href^="mailto:"]').getAttribute('href'));
    assert.equal(action.protocol, 'mailto:');
    assert.equal(action.pathname, 'support@ourney.tech');
    assert.equal(action.searchParams.get('subject'), subject);
    await page.goto(site + '/support?lang=' + lang);
    await page.locator('header a[href="/support?lang=' + lang + '#' + id + '"]').click();
    assert.equal(new URL(page.url()).pathname, '/support');
    assert.equal(new URL(page.url()).hash, '#' + id);
    assert.ok(await section.isVisible());
  }
});

test(`${engine} previews a journal day and returns to the visible platform action`, async (t) => {
  const browser = await launch();
  t.after(() => browser.close());
  const platforms = [
    { userAgent: 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/136.0.0.0 Mobile Safari/537.36',
      target: 'hero-android-dl', labels: { vi: 'Quay lại nút tải Android', en: 'Back to Android download' } },
    { userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148 Safari/604.1',
      target: 'hero-ios-beta', labels: { vi: 'Quay lại đăng ký iOS', en: 'Back to the iOS waitlist' } },
  ];
  for (const platform of platforms) {
    for (const blockHome of [false, true]) {
      const context = await landingContext(browser, {
        viewport: { width: 360, height: 800 }, isMobile: true, userAgent: platform.userAgent,
      });
      try {
        if (blockHome) await context.route('**/home.js', route => route.abort());
        const sampleAsset = '/assets/real/squad-lake.webp';
        await context.route(site + sampleAsset, route => route.fulfill({
          contentType: 'image/webp', path: fileURLToPath(new URL('.' + sampleAsset, root)),
        }));
        const page = await context.newPage();
        const apkRequests = [];
        page.on('request', request => {
          if (/\.apk$/i.test(new URL(request.url()).pathname)) apkRequests.push(request.url());
        });
        for (const [lang, label] of [['vi', 'Xem thử một ngày'], ['en', 'Preview a day']]) {
          await page.goto(site + '/?lang=' + lang);
          const preview = page.getByRole('link', {name: label, exact: true});
          const bounds = await preview.boundingBox();
          assert.ok(bounds && bounds.y >= 0 && bounds.y + bounds.height <= 800);
          await preview.focus();
          await page.keyboard.press('Enter');
          await page.waitForFunction(() => document.activeElement.id === 'sample-day');
          const card = page.locator('#sample-day').locator('..');
          const photo = card.getByRole('img');
          await page.waitForFunction(img => {
            const bounds = img.getBoundingClientRect();
            return bounds.top >= 0 && bounds.bottom <= innerHeight && img.complete && img.naturalWidth > 0;
          }, await photo.elementHandle());
          assert.ok(await photo.evaluate(async img => {
            await img.decode();
            return Boolean(img.alt && img.naturalWidth && img.naturalHeight);
          }));
          assert.equal(await card.getByRole('link').count(), 1);
          const back = card.getByRole('link', {name: platform.labels[lang], exact: true});
          assert.equal(await back.getAttribute('href'), '#' + platform.target);
          await back.focus();
          await page.keyboard.press('Enter');
          await page.waitForFunction(target => document.activeElement.id === target, platform.target);
          assert.deepEqual(apkRequests, []);
        }
      } finally {
        await context.close();
      }
    }
  }
});
