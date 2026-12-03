import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';

// Load the Pages ES module without changing the static site's package type.
const source = await readFile(new URL('../functions/assets/loops/[[path]].js', import.meta.url), 'utf8');
const { onRequest } = await import(`data:text/javascript;base64,${Buffer.from(source).toString('base64')}`);
const body = Uint8Array.from({ length: 200 }, (_, i) => i);
const headers = {
  'Content-Type': 'video/mp4',
  'Content-Length': '200',
  'Cache-Control': 'public, max-age=31536000, immutable',
  'Content-Security-Policy': "default-src 'self'",
  'Transfer-Encoding': 'chunked',
  ETag: '"loop-v2"',
};
async function request(extra = {}, method = 'GET', status = 200, bytes = body) {
  const req = new Request('https://example.test/assets/loops/loop-1.v2.mp4', { method, headers: extra });
  return onRequest({
    request: req,
    env: { ASSETS: { fetch: async url => {
      assert.equal(url, req.url, 'fetch the full static asset without forwarding Range');
      return new Response(bytes, { status, headers });
    } } },
    next: () => new Response('passed through', { status: 202 }),
  });
}
function preserved(response) {
  for (const [key, value] of Object.entries(headers)) {
    if (!['Content-Length', 'Transfer-Encoding'].includes(key)) assert.equal(response.headers.get(key), value);
  }
  assert.equal(response.headers.get('Accept-Ranges'), 'bytes');
}
test('no Range preserves full response and static headers', async () => {
  const res = await request();
  assert.equal(res.status, 200);
  preserved(res);
  assert.equal(res.headers.get('Content-Length'), '200');
  assert.deepEqual(new Uint8Array(await res.arrayBuffer()), body);
});
for (const [range, start, end] of [
  ['bytes=0-99', 0, 99], ['bytes=100-', 100, 199], ['bytes=-50', 150, 199],
  ['bytes=190-999', 190, 199], ['bytes=-999', 0, 199],
  ['bytes=0-99999999999999999999999999999', 0, 199],
]) test(range, async () => {
  const res = await request({ Range: range });
  assert.equal(res.status, 206);
  preserved(res);
  assert.equal(res.headers.get('Content-Range'), `bytes ${start}-${end}/200`);
  assert.equal(res.headers.get('Content-Length'), String(end - start + 1));
  assert.equal(res.headers.get('Transfer-Encoding'), null, 'fixed length slices must not retain chunked framing');
  assert.deepEqual(new Uint8Array(await res.arrayBuffer()), body.slice(start, end + 1));
});
for (const range of ['bytes=200-', 'bytes=300-400', 'bytes=-0', 'bytes=99999999999999999999999999999-']) {
  test(`unsatisfiable ${range}`, async () => {
    const res = await request({ Range: range });
    assert.equal(res.status, 416);
    preserved(res);
    assert.equal(res.headers.get('Content-Range'), 'bytes */200');
    assert.equal(res.headers.get('Content-Length'), '0');
    assert.equal(await res.text(), '');
  });
}
for (const range of ['bytes=0-9,20-29', 'bytes=oops', 'items=0-99', 'bytes=10-5', 'bytes=-', 'bytes=1.5-9']) {
  test(`invalid or multi-range falls back: ${range}`, async () => {
    const res = await request({ Range: range });
    assert.equal(res.status, 200);
    assert.equal(res.headers.get('Content-Range'), null);
    assert.deepEqual(new Uint8Array(await res.arrayBuffer()), body);
  });
}
for (const validator of ['"old"', 'W/"loop-v2"', 'Wed, 02 Dec 2026 00:00:00 GMT']) {
  test(`If-Range mismatch falls back: ${validator}`, async () => {
    const res = await request({ Range: 'bytes=0-99', 'If-Range': validator });
    assert.equal(res.status, 200);
    assert.deepEqual(new Uint8Array(await res.arrayBuffer()), body);
  });
}
test('matching strong If-Range permits partial response', async () => {
  const res = await request({ Range: 'bytes=0-99', 'If-Range': '"loop-v2"' });
  assert.equal(res.status, 206);
  assert.equal((await res.arrayBuffer()).byteLength, 100);
});
for (const range of [null, 'bytes=0-99', 'bytes=300-']) test(`HEAD ${range}`, async () => {
  const res = await request(range ? { Range: range } : {}, 'HEAD');
  assert.equal(res.status, range === null ? 200 : range === 'bytes=0-99' ? 206 : 416);
  assert.equal(res.headers.get('Content-Length'), range === null ? '200' : range === 'bytes=0-99' ? '100' : '0');
  assert.equal(res.body, null);
  if (range) assert.equal(res.headers.get('Transfer-Encoding'), null);
});
test('other methods pass through', async () => {
  const res = await request({}, 'POST');
  assert.equal(res.status, 202);
  assert.equal(await res.text(), 'passed through');
});
test('missing assets retain status rather than becoming a partial video', async () => {
  const res = await request({ Range: 'bytes=0-99' }, 'GET', 404);
  assert.equal(res.status, 404);
  assert.equal(res.headers.get('Accept-Ranges'), 'bytes');
});
test('empty asset has no satisfiable range', async () => {
  const res = await request({ Range: 'bytes=0-' }, 'GET', 200, new Uint8Array());
  assert.equal(res.status, 416);
  assert.equal(res.headers.get('Content-Range'), 'bytes */0');
});
