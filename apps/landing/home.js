(() => {
  'use strict';
  const root = document.documentElement;
  const $ = (id) => document.getElementById(id);
  const ua = navigator.userAgent || '';
  const hint = navigator.userAgentData?.platform || '';
  const touch = navigator.maxTouchPoints || 0;
  const ios = /^(ios|ipad|ipados|iphone|ipod)$/i.test(hint) || /iPhone|iPad|iPod|FBIOS/i.test(ua) || (/Macintosh/i.test(ua) && touch > 1);
  const android = /^android$/i.test(hint) || /Android/i.test(ua) || (/X11;\s*Linux/i.test(ua) && touch > 1 && matchMedia('(pointer: coarse)').matches);
  root.dataset.platform = ios ? 'ios' : android ? 'android' : 'desktop';
  const themeButton = $('theme-toggle');
  const dark = () => root.dataset.theme ? root.dataset.theme === 'dark' : matchMedia('(prefers-color-scheme: dark)').matches;
  const syncTheme = () => themeButton?.setAttribute('aria-pressed', String(dark()));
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
      a.textContent = ios ? 'Nhận tin bản iPhone' : android ? 'Tải cho Android' : 'Tải Ourney';
      a.href = ios ? '#iphone' : android ? '/Ourney.apk' : '#tai';
    });
    if (ios) {
      $('hero-cta').textContent = 'Nhận tin khi có bản iPhone';
      $('hero-cta').href = '#iphone';
      $('hero-note').textContent = 'Bản iPhone chưa có. Để lại email, có bản chúng tôi báo bạn.';
      $('hero-ios').hidden = true;
    } else if (android) $('hero-ios').hidden = true;
  }
  platformCopy();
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
  // PHASE3
  // VIDEO
})();
