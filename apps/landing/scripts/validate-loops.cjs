const fs = require('node:fs');
const assert = require('node:assert/strict');
const { chromium, webkit, devices } = require('playwright');
const base = process.env.LANDING_BASE_URL || 'http://127.0.0.1:8822';
const outputDir = process.env.LANDING_EVIDENCE_DIR || require('node:path').join(__dirname, '../.wrangler/loop-validation');
fs.mkdirSync(outputDir, { recursive: true });
const results = [];
async function context(browser, options) {
  const c = await browser.newContext(options);
  await c.route('https://**/*', r => r.fulfill({ status: 204, body: '', contentType: 'text/javascript' }));
  return c;
}
(async () => {
  for (const engine of ['chromium', 'webkit']) {
    const b = await (engine === 'chromium' ? chromium.launch({ channel: 'chrome' }) : webkit.launch());
    try {
      for (const lang of ['vi', 'en']) {
        const c = await context(b, { ...devices['iPhone 13'], colorScheme: 'light' });
        const p = await c.newPage(); const errors = [], network = [];
        p.on('console', m => { if (m.type() === 'error') errors.push(m.text()); });
        p.on('pageerror', e => errors.push(e.message));
        p.on('request', req => { if (/loop-\d(?:\.v2)?\.(webm|mp4)/.test(req.url())) network.push({ url: req.url(), elapsed: Date.now(), scrollY: null }); });
        await p.goto(base + '/?lang=' + lang); await p.waitForTimeout(500);
        assert.equal(network.length, 0, 'no early video fetch');
        assert.equal(await p.locator('#hero video').count(), 0);
        const labels = await p.locator('video').evaluateAll(v => v.map(x => x.getAttribute('aria-label')));
        assert(labels.every(x => x && !x.includes('?')), 'labels retain diacritics');
        const times = [];
        for (let n = 1; n <= 5; n++) {
          const v = p.locator(`video[poster*="loop-${n}"]`);
          await v.scrollIntoViewIfNeeded();
          await p.waitForFunction(n => { const v = document.querySelector(`video[poster*="loop-${n}"]`); return !v.paused && v.currentTime > 0.2; }, n, { timeout: 12000 });
          const duration = await v.evaluate(v => v.duration);
          assert(Number.isFinite(duration) && duration > 1, 'finite duration');
          await v.evaluate(v => { v.currentTime = v.duration - 0.3; });
          await p.waitForFunction(n => !document.querySelector(`video[poster*="loop-${n}"]`).seeking, n);
          const t1 = await v.evaluate(v => v.currentTime);
          assert(t1 > duration - 0.5, 'seek actually reached seam');
          await p.waitForTimeout(1000);
          const state = await v.evaluate(v => ({ time: v.currentTime, paused: v.paused, muted: v.muted, inline: v.playsInline, controls: v.controls, error: v.error?.message }));
          assert(state.time < 1 && !state.paused, 'wrapped and still playing');
          assert(!state.paused && state.muted && state.inline && !state.controls && !state.error);
          times.push({ n, duration, t1, ...state });

        }
        await p.evaluate(() => scrollTo(0, 0)); await p.waitForTimeout(500);
        assert(await p.locator('video').evaluateAll(v => v.every(x => x.paused)), 'offscreen videos pause');
        assert.equal(await p.evaluate(() => document.documentElement.scrollWidth > innerWidth), false);
        assert.deepEqual(errors, []);
        results.push({ engine, lang, errors, labels, times, mediaRequests: network });
        await c.close();

        const reduced = await context(b, { ...devices['iPhone 13'], reducedMotion: 'reduce' });
        const q = await reduced.newPage(), fetched = [];
        q.on('request', r => { if (/\.(mp4|webm)(\?|$)/.test(r.url())) fetched.push(r.url()); });
        await q.goto(base + '/?lang=' + lang);
        for (const v of await q.locator('video').all()) await v.scrollIntoViewIfNeeded();
        await q.waitForTimeout(300);
        assert.deepEqual(fetched, []);
        assert(await q.locator('video').evaluateAll(v => v.every(x => x.paused && !x.currentSrc)));
        results.push({ engine, lang, reducedMotion: true, mediaRequests: fetched });
        await reduced.close();
      }
      if (engine === 'chromium') {
        for (const lang of ['vi', 'en']) for (const width of [390, 1440]) for (const colorScheme of ['light', 'dark']) {
          const c = await context(b, { viewport: { width, height: 844 }, colorScheme, reducedMotion: 'reduce' });
          const p = await c.newPage(); await p.goto(base + '/?lang=' + lang);
          for (const s of await p.locator('main section').all()) await s.scrollIntoViewIfNeeded();
          await p.evaluate(() => document.fonts.ready); await p.evaluate(() => scrollTo(0, 0));
          await p.screenshot({ path: `${outputDir}/${lang}-${width}-${colorScheme}.png`, fullPage: true, animations: 'disabled' });
          assert.equal(await p.evaluate(() => document.documentElement.scrollWidth > innerWidth), false);
          const sizes = await p.locator('.phone-step video').evaluateAll(v => v.map(x => ({ videoWidth: x.getBoundingClientRect().width, phoneWidth: x.parentElement.getBoundingClientRect().width, text12px: x.getBoundingClientRect().width / 420 * 12, text13px: x.getBoundingClientRect().width / 420 * 13 })));
          const howHeight = await p.locator('#how').evaluate(x => x.getBoundingClientRect().height);
          results.push({ lang, width, colorScheme, overflow: false, sizes, howHeight });
          await c.close();
        }
      }
    } finally { await b.close(); }
  }
})().then(() => { fs.writeFileSync(outputDir + '/validation.json', JSON.stringify(results, null, 2)); console.log('PASS', results.length, 'browser, motion and screenshot cases'); }).catch(e => { fs.writeFileSync(outputDir + '/validation-partial.json', JSON.stringify(results, null, 2)); console.error(e); process.exitCode = 1; });
