(() => {
  'use strict';
  const root = document.documentElement;
  const $ = (id) => document.getElementById(id);
  let english = null;
  const translate = text => english?.phrases[text] || text;
  const ua = navigator.userAgent || '';
  const hint = navigator.userAgentData?.platform || '';
  const touch = navigator.maxTouchPoints || 0;
  const ios = /^(ios|ipad|ipados|iphone|ipod)$/i.test(hint) || /iPhone|iPad|iPod|FBIOS/i.test(ua) || (/Macintosh/i.test(ua) && touch > 1);
  const android = /^android$/i.test(hint) || /Android/i.test(ua) || (/X11;\s*Linux/i.test(ua) && touch > 1 && matchMedia('(pointer: coarse)').matches);
  root.dataset.platform = ios ? 'ios' : android ? 'android' : 'desktop';
  const themeButton = $('theme-toggle');
  const dark = () => root.dataset.theme ? root.dataset.theme === 'dark' : matchMedia('(prefers-color-scheme: dark)').matches;
  const syncTheme = () => {
    themeButton?.setAttribute('aria-pressed', String(dark()));
    document.querySelectorAll('meta[name="theme-color"]').forEach(el => { el.content = dark() ? '#1B1916' : '#FFF8EE'; });
  };
  syncTheme();
  matchMedia('(prefers-color-scheme: dark)').addEventListener('change', syncTheme);
  themeButton?.addEventListener('click', () => {
    const theme = dark() ? 'light' : 'dark';
    root.dataset.theme = theme;
    try { localStorage.setItem('ourney-theme', theme); } catch (_) {}
    syncTheme();
  });
  function platformCopy() {
    document.querySelectorAll('[data-platform-cta]').forEach(a => {
      a.textContent = translate(ios ? 'Nhận tin bản iPhone' : android ? 'Tải cho Android' : 'Tải Ourney');
      a.href = ios ? '#iphone' : android ? '/Ourney.apk' : '#tai';
    });
    if (ios) {
      $('hero-cta').textContent = translate('Nhận tin khi có bản iPhone');
      $('hero-cta').href = '#iphone';
      $('hero-note').textContent = translate('Bản iPhone chưa có. Để lại email, có bản chúng tôi báo bạn.');
      $('hero-ios').hidden = true;
    } else if (android) $('hero-ios').hidden = true;
  }
  platformCopy();
  if (new URLSearchParams(location.search).get('lang') === 'en') {
    fetch('/copy-en.json').then(response => { if (!response.ok) throw new Error('copy'); return response.json(); }).then(copy => {
      english = copy; root.lang = 'en'; document.title = copy.title;
      document.querySelector('script[type="application/ld+json"]').textContent = JSON.stringify(copy.schema);
      document.querySelectorAll('[data-copy]').forEach(el => { const value = copy.text[el.dataset.copy]; if (value !== undefined) el.textContent = value; });
      ['alt', 'aria-label'].forEach(name => document.querySelectorAll('[data-copy-' + name + ']').forEach(el => {
        const value = copy.text[el.getAttribute('data-copy-' + name)]; if (value !== undefined) el.setAttribute(name, value);
      }));
      $('language').href = '/'; $('language').lang = 'vi';
      document.querySelector('#link-canonical').href = copy.og_url;
      for (const [selector, value] of [
        ['meta[name="description"],#meta-og-desc,#meta-tw-desc',copy.meta_desc],
        ['#meta-og-title,#meta-tw-title',copy.title],['#meta-og-url,#meta-tw-url',copy.og_url],
        ['#meta-og-image,#meta-og-image-secure,#meta-tw-image',copy.og_image],
        ['#meta-og-image-alt,#meta-tw-image-alt',copy.og_image_alt],['#meta-og-locale','en_US'],['#meta-og-locale-alt','vi_VN'],
      ]) document.querySelectorAll(selector).forEach(el => { el.content = value; });
      platformCopy();
    }).catch(() => { /* The server-rendered page remains usable without the dictionary. */ });
  }
  const dock = document.querySelector('.dock');
  let heroVisible = true, downloadVisible = false, playing = false;
  const updateDock = () => { dock.hidden = heroVisible || downloadVisible || playing; };
  const observer = new IntersectionObserver(entries => {
    entries.forEach(e => {
      if (e.target.id === 'hero-actions') heroVisible = e.isIntersecting;
      else if (e.target.id === 'tai') downloadVisible = e.isIntersecting;
      else if (e.target.id === 'calendar' && e.isIntersecting) { e.target.classList.add('seen'); observer.unobserve(e.target); }
    });
    updateDock();
  });
  ['hero-actions', 'tai', 'calendar'].forEach(id => { if ($(id)) observer.observe($(id)); });
  
  if (ios) $('iphone')?.parentElement.prepend($('iphone'));
  const dialog = $('screen-dialog');
  document.querySelectorAll('[data-screen]').forEach(button => button.addEventListener('click', () => {
    $('screen-title').textContent = button.querySelector('.type-name').textContent;
    const img = new Image(); img.width = 390; img.height = 844; img.decoding = 'async';
    img.alt = button.querySelector('.type-description').textContent;
    img.src = '/assets/screens/home-j-' + button.dataset.screen + (root.lang === 'en' ? '-en' : '') + '.webp';
    $('screen-content').replaceChildren(img); dialog.showModal();
  }));
  $('close-dialog')?.addEventListener('click', () => dialog.close());
  const form = $('waitlist-form'), email = $('email'), message = $('form-msg');
  const endpoint = document.querySelector('meta[name="ourney-waitlist-endpoint"]').content;
  form?.addEventListener('submit', async event => {
    event.preventDefault(); if (form.getAttribute('aria-busy') === 'true') return;
    const announce = text => { message.textContent = translate(text); };
    $('waitlist-follow').hidden = true;
    if (!email.value.trim() || !email.checkValidity()) { email.setAttribute('aria-invalid', 'true'); announce('Email chưa đúng. Bạn kiểm tra lại nhé.'); email.focus(); return; }
    email.removeAttribute('aria-invalid'); const submit = form.querySelector('button');
    form.setAttribute('aria-busy', 'true'); submit.disabled = true; announce('Đang gửi…');
    try {
      const response = await fetch(endpoint, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ email: email.value.trim(), lang: root.lang === 'en' ? 'en' : 'vi', platforms: ['ios'], source: 'landing', website: $('website').value }) });
      if (response.ok && (await response.json())?.ok === true) { form.reset(); announce('Đã ghi email của bạn. Có bản iPhone, chúng tôi sẽ gửi email.'); $('waitlist-follow').hidden = false; }
      else if (response.status === 400) { announce('Email chưa đúng. Bạn kiểm tra lại nhé.'); email.setAttribute('aria-invalid', 'true'); email.focus(); }
      else if (response.status === 429) announce('Bạn vừa gửi nhiều lần. Đợi vài phút rồi thử lại nhé.');
      else announce('Chưa gửi được. Bạn thử lại sau vài phút nhé.');
    } catch (_) { announce('Chưa gửi được. Bạn thử lại sau vài phút nhé.'); }
    finally { form.removeAttribute('aria-busy'); submit.disabled = false; }
  });
  if (form) { form.hidden = false; $('waitlist-help').hidden = true; }

  
  const video = $('bakery-video');
  $('play-video')?.addEventListener('click', async () => {
    $('play-video').hidden = true; video.hidden = false;
    video.src = '/assets/video/ourney-bakery-720.mp4'; video.focus();
    try { await video.play(); } catch (_) { /* Native controls allow retry. */ }
  }, { once: true });
  ['play', 'pause', 'ended', 'error'].forEach(type => video?.addEventListener(type, () => {
    playing = !video.paused && !video.ended && !video.error; updateDock();
  }));

})();
