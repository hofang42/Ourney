const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');
const phase = process.argv[2] || 'after';
const output = process.env.LANDING_EVIDENCE_DIR;
assert(output, 'Set LANDING_EVIDENCE_DIR');
fs.mkdirSync(output, { recursive: true });
const base = process.env.LANDING_BASE_URL || 'http://127.0.0.1:8840';
(async () => {
  const browser = await chromium.launch({ channel: 'chrome' });
  const results = [];
  try {
    for (const width of [360, 390, 430, 1440]) for (const lang of ['vi', 'en']) for (const colorScheme of ['light', 'dark']) {
      const context = await browser.newContext({ viewport: { width, height: 900 }, colorScheme });
      const errors = [], payloads = [];
      await context.route('https://**/*', route => {
        const req = route.request();
        if (req.method() === 'POST') payloads.push({ url: req.url(), method: req.method(), body: req.postDataJSON() });
        return route.fulfill({ status: req.method() === 'OPTIONS' ? 204 : 200, contentType: req.url().includes('beacon') ? 'text/javascript' : 'application/json', headers: { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'content-type' }, body: req.method() === 'OPTIONS' ? '' : req.url().includes('beacon') ? '' : '{"ok":true}' });
      });
      const page = await context.newPage();
      page.on('console', m => { if (m.type() === 'error') errors.push(m.text()); });
      page.on('pageerror', e => errors.push(e.message));
      await page.goto(`${base}/?lang=${lang}`);
      await page.evaluate(() => document.fonts.ready);
      await page.locator('#beta').scrollIntoViewIfNeeded();
      await page.waitForTimeout(400);
      const geometry = await page.evaluate(() => {
        const rect = el => { const r = el.getBoundingClientRect(); return { x: r.x, y: r.y, right: r.right, bottom: r.bottom, width: r.width, height: r.height }; };
        const cards = [...document.querySelectorAll('.beta-doors > div')].map(card => {
          const box = rect(card);
          const outside = [...card.querySelectorAll('*')].filter(el => {
            const r = rect(el); return r.width && r.height && (r.x < box.x || r.right > box.right + 0.1 || r.y < box.y || r.bottom > box.bottom + 0.1);
          }).map(el => ({ tag: el.tagName, id: el.id, box: rect(el) }));
          const buttons = [...card.querySelectorAll('.btn')].map(el => ({ box: rect(el), shadow: getComputedStyle(el).boxShadow }));
          const style = getComputedStyle(card);
          return { box, outside, buttons, padding: parseFloat(style.paddingLeft), border: parseFloat(style.borderTopWidth) };
        });
        const h = document.querySelector('.cta-h');
        return { scrollWidth: document.documentElement.scrollWidth, clientWidth: document.documentElement.clientWidth, headingLines: Math.round(h.getBoundingClientRect().height / parseFloat(getComputedStyle(h).lineHeight)), cards };
      });
      const stem = `${phase}-${lang}-${width}-${colorScheme}`;
      await page.locator('#beta').screenshot({ path: path.join(output, `${stem}-beta.png`) });
      await page.locator('footer').screenshot({ path: path.join(output, `${stem}-footer.png`) });
      if ([390, 1440].includes(width)) {
        for (const v of await page.locator('video').all()) await v.scrollIntoViewIfNeeded();
        await page.evaluate(() => scrollTo(0, 0));
        await page.waitForTimeout(500);
        await page.screenshot({ path: path.join(output, `${stem}-full.png`), fullPage: true });
      }
      let violations;
      if (phase === 'after') {
        assert.equal(await page.locator('footer a[href="/credits"]').innerText(), lang === 'vi' ? 'Nguồn ảnh' : 'Photo credits');
        assert.equal(await page.locator('.photo-credits').count(), 0);
        await page.evaluate(fs.readFileSync(require.resolve('axe-core/axe.min.js'), 'utf8'));
        violations = await page.evaluate(async () => (await axe.run()).violations.map(v => ({ id: v.id, nodes: v.nodes.map(n => n.target) })));
      }
      if (width === 390 && colorScheme === 'light') {
        await page.locator('#email').fill('mobile-check@example.com');
        await page.locator('#beta-form button').click();
        await page.waitForFunction(() => !document.querySelector('#beta-form').hasAttribute('aria-busy'));
        assert.equal(payloads.length, 1);
      }
      const result = { width, lang, colorScheme, geometry, errors, payloads, violations };
      results.push(result);
      fs.writeFileSync(path.join(output, `${phase}-validation.json`), JSON.stringify(results, null, 2));
      if (phase === 'after') {
        assert.equal(geometry.scrollWidth, geometry.clientWidth, stem + ' page overflow');
        assert(geometry.headingLines <= 2, stem + ' heading exceeds two lines');
        for (const card of geometry.cards) {
          assert.deepEqual(card.outside, [], stem + ' card overflow');
          assert.equal(card.border, 2, stem + ' card border');
          for (const { box } of card.buttons) {
            assert(box.height >= 52, stem + ' touch target');
            assert(box.right + 5 <= card.box.right - 10, stem + ' shadow containment');
            assert(Math.abs(box.width - (card.box.width - 2 * card.padding - 4)) < 1, stem + ' full width button');
          }
        }
        assert.deepEqual(errors, [], stem + ' console');
        assert.deepEqual(violations, [], stem + ' axe');
        const baseline = JSON.parse(fs.readFileSync(path.join(output, 'before-validation.json'))).find(r => r.width === width && r.lang === lang && r.colorScheme === colorScheme);
        assert.deepEqual(payloads, baseline.payloads, stem + ' unchanged intercepted payload');
      }
      console.log(stem, JSON.stringify({ geometry, errors, violations, payloads }));
      await context.close();
    }
  } finally { await browser.close(); }
})();
