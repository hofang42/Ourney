export async function onRequest(context) {
  const { request } = context;
  if (request.method !== 'GET' && request.method !== 'HEAD') return context.next();

  // Fetch by URL so Range/If-Range cannot make ASSETS return a partial body.
  // The static binding applies _headers; retain them on every response.
  const asset = await context.env.ASSETS.fetch(request.url);
  const headers = new Headers(asset.headers);
  headers.set('Accept-Ranges', 'bytes');
  const full = () => new Response(request.method === 'HEAD' ? null : asset.body, {
    status: asset.status, statusText: asset.statusText, headers,
  });
  const range = request.headers.get('Range');
  if (asset.status !== 200 || !range) return full();

  const ifRange = request.headers.get('If-Range');
  const etag = headers.get('ETag');
  if (ifRange !== null && (!etag || etag.startsWith('W/') || !ifRange.startsWith('"') || ifRange !== etag)) {
    return full();
  }

  const match = /^bytes=(\d*)-(\d*)$/i.exec(range);
  if (!match || (!match[1] && !match[2])) return full();
  const first = match[1] ? BigInt(match[1]) : null;
  const last = match[2] ? BigInt(match[2]) : null;
  if (first !== null && last !== null && first > last) return full();

  const data = await asset.arrayBuffer();
  const total = BigInt(data.byteLength);
  const start = first === null ? (last < total ? total - last : 0n) : first;
  const end = first === null || last === null || last >= total ? total - 1n : last;
  // A replacement body has fixed length, so upstream chunked framing no longer applies.
  headers.delete('Transfer-Encoding');
  if (total === 0n || start >= total || end < start) {
    headers.set('Content-Range', `bytes */${total}`);
    headers.set('Content-Length', '0');
    return new Response(null, { status: 416, headers });
  }

  headers.set('Content-Range', `bytes ${start}-${end}/${total}`);
  headers.set('Content-Length', String(end - start + 1n));
  return new Response(request.method === 'HEAD' ? null : data.slice(Number(start), Number(end + 1n)), {
    status: 206, headers,
  });
}
