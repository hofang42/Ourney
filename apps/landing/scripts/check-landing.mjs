import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { extname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { test } from 'node:test';
import { createHash } from 'node:crypto';
import { chromium, firefox, webkit } from 'playwright';

const site = 'http://landing.test';
const root = new URL('../', import.meta.url);
const landingUrl = site + '/';
const mime = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.woff2': 'font/woff2',
  '.json': 'application/json',
  '.avif': 'image/avif',
  '.webp': 'image/webp',
  '.svg': 'image/svg+xml',
  '.mp4': 'video/mp4',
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
    return route.fulfill({ contentType: type, path: fileURLToPath(file) });
  });
  return context;
}

const engines = {
  chrome: () => chromium.launch({ channel: 'chrome' }),
  firefox: () => firefox.launch({ executablePath: process.env.LANDING_FIREFOX_PATH }),
  webkit: () => webkit.launch({ executablePath: process.env.LANDING_WEBKIT_PATH }),
};
const engine = process.env.LANDING_BROWSER || 'chrome';
const launch = engines[engine];
assert.ok(launch, 'LANDING_BROWSER must be chrome, firefox, or webkit');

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

  const faces = [
    { family: 'Bricolage', weight: 700 },
    { family: 'Be Vietnam Pro', weight: 400 },
    { family: 'Be Vietnam Pro', weight: 600 },
  ];
  for (const { family, weight } of faces) {
    const font = `${weight} 72px "${family}"`;
    const results = await page.evaluate(async ({ font, family }) => {
      const vietnamese = 'Mỗi lần làm, chụp một tấm. Ourney xếp chúng theo ngày. Nguyễn Thị Ánh · Đà Lạt · ệ ữ ấ ễ ặ ộ ỳ ỵ';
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
    assert.ok(results.vietnameseDelta < 1, `${font} shapes decomposed Vietnamese differently: ${JSON.stringify(results)}`);
    if (family === 'Be Vietnam Pro') {
      assert.ok(Math.abs(results.film - results.separatedFilm) > 0.1, `${font} did not substitute fi in film`);
      assert.ok(Math.abs(results.film - results.unicodeFilm) < 1, `${font} did not render the fi ligature glyph`);
      assert.ok(Math.abs(results.fl - results.unicodeFl) < 1, `${font} did not render the fl ligature glyph`);
    }
  }
  assert.deepEqual(fontErrors, []);
});

test(`${engine} keeps the primary action visible and respects platform, theme and reduced motion`, async (t) => {
  const browser = await launch(); t.after(() => browser.close());
  for (const [platform, userAgent] of [
    ['android', 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/130.0.0.0 Mobile Safari/537.36'],
    ['ios', 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Mobile Safari/604.1'],
    ['desktop', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/130.0.0.0 Safari/537.36'],
  ]) {
    const context = await landingContext(browser, { viewport: { width: 390, height: 844 }, userAgent, reducedMotion: 'reduce', colorScheme: 'dark' });
    const page = await context.newPage(); const errors = []; page.on('pageerror', e => errors.push(e.message));
    await page.goto(site); await page.evaluate(() => document.fonts.ready);
    assert.equal(await page.locator('html').getAttribute('data-platform'), platform);
    const box = await page.locator('#hero-cta').boundingBox(); assert.ok(box.y + box.height < 844);
    assert.equal(await page.locator('#hero-cta').getAttribute('href'), platform === 'ios' ? '#iphone' : '/Ourney.apk');
    assert.equal(await page.locator('#theme-toggle').getAttribute('aria-pressed'), 'true');
    await page.locator('#theme-toggle').click(); assert.equal(await page.locator('html').getAttribute('data-theme'), 'light');
    assert.equal(await page.locator('.print').first().evaluate(el => getComputedStyle(el).animationName), 'none');
    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth > innerWidth), false);
    assert.deepEqual(errors, []); await context.close();
  }
});

test('home inline scripts are allowed by both deployment CSPs', async () => {
  const html = await readFile(new URL('index.html', root), 'utf8');
  const headers = await readFile(new URL('_headers', root), 'utf8');
  const vercel = await readFile(new URL('vercel.json', root), 'utf8');
  for (const [, script] of html.matchAll(/<script(?![^>]*\bsrc=)[^>]*>([\s\S]*?)<\/script>/g)) {
    const hash = createHash('sha256').update(script).digest('base64');
    assert.ok(headers.includes(hash)); assert.ok(vercel.includes(hash));
  }
  assert.doesNotMatch(html, /i-flame|streak|liên tiếp|🔥/i);
});

test(`${engine} submits only iOS JSON to an intercepted waitlist and recovers after failure`, async (t) => {
  const browser = await launch(); t.after(() => browser.close());
  const context = await landingContext(browser);
  const html = await readFile(new URL('index.html', root), 'utf8');
  const endpoint = html.match(/name="ourney-waitlist-endpoint" content="([^"]+)"/)[1];
  const requests = []; let status = 500;
  await context.route(endpoint, async route => {
    if (route.request().method() !== 'OPTIONS') requests.push(route.request().postDataJSON());
    await route.fulfill({status: route.request().method() === 'OPTIONS' ? 204 : status,
      headers: {'access-control-allow-origin': site, 'access-control-allow-methods': 'POST, OPTIONS', 'access-control-allow-headers': 'content-type'},
      contentType: 'application/json', body: route.request().method() === 'OPTIONS' ? undefined : JSON.stringify({ok:status===200})});
  });
  const page = await context.newPage(); await page.goto(site);
  await page.locator('#email').fill('reader@example.test');
  await page.locator('#waitlist-form button').click();
  await page.locator('#form-msg').getByText('Chưa gửi được. Bạn thử lại sau vài phút nhé.').waitFor();
  assert.equal(await page.locator('#email').inputValue(),'reader@example.test');
  status = 200; await page.locator('#waitlist-form button').click();
  await page.locator('#form-msg').getByText('Đã ghi email của bạn. Có bản iPhone, chúng tôi sẽ gửi email.').waitFor();
  assert.equal(await page.locator('#email').inputValue(),'');
  assert.equal(await page.locator('#waitlist-follow').isVisible(),true);
  assert.deepEqual(requests,Array(2).fill({email:'reader@example.test',lang:'vi',platforms:['ios'],source:'landing',website:''}));
  await page.locator('#hoi-dap summary').first().focus(); await page.keyboard.press('Enter');
  assert.equal(await page.locator('#hoi-dap details').first().getAttribute('open'),'');
  await context.close();
  const noJS = await landingContext(browser,{javaScriptEnabled:false}); const fallback = await noJS.newPage(); await fallback.goto(site);
  assert.equal(await fallback.locator('#waitlist-form').isVisible(),false);
  assert.equal(await fallback.locator('#waitlist-help').isVisible(),true);
});

test(`${engine} defers video and screenshot requests until keyboard activation`, async (t) => {
  const browser = await launch(); t.after(() => browser.close());
  const context = await landingContext(browser,{viewport:{width:390,height:844}});
  const page = await context.newPage(); const media = [];
  page.on('request',r => {if (/\.mp4|home-j-/.test(r.url())) media.push(r.url());});
  await page.goto(site); await page.locator('#play-video').scrollIntoViewIfNeeded();
  assert.deepEqual(media, []);
  await page.locator('[data-screen]').first().focus(); await page.keyboard.press('Enter');
  assert.equal(await page.locator('#screen-dialog').evaluate(el=>el.open),true);
  await page.keyboard.press('Escape'); assert.equal(await page.locator('#screen-dialog').evaluate(el=>el.open),false);
  await page.locator('#play-video').focus(); await page.keyboard.press('Enter');
  assert.equal(await page.locator('#bakery-video').getAttribute('src'),'/assets/video/ourney-bakery-720.mp4');
  await page.waitForFunction(()=>document.querySelector('#bakery-video').readyState>=2);
  await page.locator('#bakery-video').evaluate(el=>el.play());
  assert.equal(await page.locator('.dock').isVisible(),false);
  assert.ok(media.some(url=>url.endsWith('.mp4')));
});

test(`${engine} loads English copy only for lang=en`, async (t) => {
  const browser = await launch(); t.after(()=>browser.close()); const context = await landingContext(browser);
  const page = await context.newPage(); let dictionaries = 0;
  page.on('request',r=>{if(r.url().endsWith('/copy-en.json'))dictionaries++;});
  await page.goto(site); assert.equal(dictionaries,0);
  await page.goto(site+'/?lang=en'); await page.waitForFunction(()=>document.documentElement.lang==='en');
  assert.equal(dictionaries,1); assert.match(await page.locator('h1').textContent(),/Take a photo/);
  assert.equal(await page.locator('#link-canonical').getAttribute('href'),'https://ourney.tech/?lang=en');
  assert.equal(await page.locator('#language').textContent(),'VI');
  assert.equal(await page.locator('label[for=email]').textContent(),'Email for iPhone availability');
});

