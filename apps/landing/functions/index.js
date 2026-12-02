import EN from '../copy-en.json' with { type: 'json' };

export async function onRequestGet(context) {
  if (new URL(context.request.url).searchParams.get('lang') !== 'en') {
    return context.next();
  }

  const response = await context.next();
  if (typeof HTMLRewriter === 'undefined' || !response.ok) return response;

  const rewriter = new HTMLRewriter()
    .on('html', { element(el) { el.setAttribute('lang', 'en'); } })
    .on('title', { element(el) { el.setInnerContent(EN.title, { html: false }); } })
    .on('#link-canonical', { element(el) { el.setAttribute('href', EN.og_url); } });

  rewriter.on('[data-copy]', { element(el) {
    const text = EN.text[el.getAttribute('data-copy')];
    if (text !== undefined) el.setInnerContent(text, { html: false });
  } });
  for (const name of ['alt', 'aria-label']) rewriter.on(`[data-copy-${name}]`, { element(el) {
    const text = EN.text[el.getAttribute(`data-copy-${name}`)];
    if (text !== undefined) el.setAttribute(name, text);
  } });
  rewriter.on('#language', { element(el) {
    el.setAttribute('href', '/'); el.setAttribute('lang', 'vi');
  } });
  rewriter.on('script[type="application/ld+json"]', { element(el) {
    el.setInnerContent(JSON.stringify(EN.schema), { html: true });
  } });

  for (const [selector, content] of [
    ['meta[name="description"], #meta-og-desc, #meta-tw-desc', EN.meta_desc],
    ['#meta-og-url, #meta-tw-url', EN.og_url],
    ['#meta-og-title, #meta-tw-title', EN.title],
    ['#meta-og-locale', 'en_US'],
    ['#meta-og-locale-alt', 'vi_VN'],
    ['#meta-og-image, #meta-og-image-secure, #meta-tw-image', EN.og_image],
    ['#meta-og-image-alt, #meta-tw-image-alt', EN.og_image_alt]
  ]) {
    rewriter.on(selector, { element(el) { el.setAttribute('content', content); } });
  }

  return rewriter.transform(response);
}

export async function onRequestHead(context) {
  const response = await onRequestGet(context);
  if (response.body && typeof response.body.cancel === 'function') {
    const cancellation = Promise.resolve(response.body.cancel()).catch(() => {});
    if (typeof context.waitUntil === 'function') context.waitUntil(cancellation);
  }
  return new Response(null, {
    status: response.status,
    statusText: response.statusText,
    headers: response.headers
  });
}
