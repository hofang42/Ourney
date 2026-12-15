(() => {
  'use strict';
  // p13-s2: keep the secondary recap replay readable at its smaller size.
  const phones = document.querySelectorAll('#phone-j, #how .phone, #squad .phone, #finish .phone, #privacy .phone');
  if (!phones.length || typeof HTMLDialogElement === 'undefined') return;
  const english = document.documentElement.lang === 'en';
  const hint = english ? 'Tap to zoom' : 'Chạm để phóng to';
  const motion = matchMedia('(prefers-reduced-motion: reduce)');
  const dialog = document.createElement('dialog');
  dialog.className = 'screen-zoom';
  dialog.setAttribute('aria-label', english ? 'App screen preview' : 'Xem màn hình ứng dụng');
  const close = document.createElement('button');
  close.type = 'button';
  close.className = 'screen-zoom-close';
  close.setAttribute('aria-label', english ? 'Close preview' : 'Đóng màn hình phóng to');
  close.innerHTML = '<svg viewBox="0 0 24 24" width="24" height="24" aria-hidden="true"><path d="m6 6 12 12M18 6 6 18" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/></svg>';
  const media = document.createElement('div');
  media.className = 'screen-zoom-media';
  dialog.append(close, media);
  document.body.append(dialog);
  let trigger, phone, scrollY = 0, bodyStyle, rootBehavior, start;

  let cleanupPreview;
  function clearMedia() {
    cleanupPreview?.();
    cleanupPreview = null;
    const video = media.querySelector('video');
    if (video) {
      video.pause();
      video.removeAttribute('src');
      video.querySelectorAll('source').forEach(source => source.removeAttribute('src'));
      video.load();
    }
    media.replaceChildren();
  }

  function showMedia() {
    clearMedia();
    const video = phone.querySelector('video');
    const image = phone.querySelector('img');
    if (video && !motion.matches) {
      const large = document.createElement('video');
      large.muted = true;
      large.autoplay = false;
      large.loop = true;
      large.playsInline = true;
      large.poster = video.poster;
      large.setAttribute('aria-label', video.getAttribute('aria-label') || hint);
      video.querySelectorAll('source').forEach(source => {
        const copy = document.createElement('source');
        copy.src = source.getAttribute('src') || source.dataset.src;
        copy.type = source.type;
        large.append(copy);
      });
      if (!large.children.length && video.currentSrc) large.src = video.currentSrc;
      const sourceToggle = phone.querySelector('.loop-toggle');
      const toggle = document.createElement('button');
      toggle.type = 'button';
      toggle.className = 'loop-toggle';
      toggle.setAttribute('aria-label', sourceToggle.getAttribute('aria-label'));
      const sync = () => {
        const paused = video.dataset.userPaused === 'true';
        toggle.setAttribute('aria-pressed', String(paused));
        toggle.textContent = sourceToggle.textContent;
        if (paused || document.hidden) large.pause();
        else large.play().catch(() => { /* Keep the poster when autoplay is unavailable. */ });
      };
      toggle.addEventListener('click', () => sourceToggle.click());
      video.addEventListener('ourney:loop-preference', sync);
      document.addEventListener('visibilitychange', sync);
      cleanupPreview = () => {
        video.removeEventListener('ourney:loop-preference', sync);
        document.removeEventListener('visibilitychange', sync);
      };
      media.append(large, toggle);
      sync();
    } else if (!video && image.parentElement.matches('picture')) {
      // Let the browser resolve the selected picture, including a pending dark source.
      const picture = image.parentElement.cloneNode(true);
      picture.removeAttribute('id');
      picture.querySelectorAll('[id]').forEach(el => el.removeAttribute('id'));
      const large = picture.querySelector('img');
      large.loading = 'eager';
      large.draggable = false;
      media.append(picture);
    } else {
      const large = document.createElement('img');
      large.draggable = false;
      large.src = video ? video.poster : image.currentSrc || image.src;
      large.alt = video ? video.getAttribute('aria-label') || hint : image.alt;
      media.append(large);
    }
  }

  phones.forEach(figure => {
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'screen-zoom-trigger';
    button.setAttribute('aria-haspopup', 'dialog');
    button.setAttribute('aria-label', hint);
    const chip = document.createElement('span');
    chip.className = 'screen-zoom-hint';
    chip.textContent = hint;
    // p13 #squad/#finish: CSS swaps this hint for a compact magnifier badge.
    const badge = figure.closest('#squad') ? 'squad-zoom-icon' : figure.closest('#finish') ? 'finish-zoom-icon' : '';
    if (badge) {
      chip.insertAdjacentHTML('beforeend', `<svg class="${badge}" viewBox="0 0 24 24" aria-hidden="true"><circle cx="10" cy="10" r="6" fill="none" stroke="currentColor" stroke-width="2"/><path d="m15 15 6 6M7 10h6M10 7v6" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/></svg>`);
    }
    button.append(chip);
    figure.append(button);
    button.addEventListener('click', () => {
      if (dialog.open) return;
      // A reopen can beat the queued close event. Keep the original page position.
      if (!trigger) {
        scrollY = window.scrollY;
        bodyStyle = document.body.getAttribute('style');
        rootBehavior = document.documentElement.style.scrollBehavior;
        document.documentElement.style.scrollBehavior = 'auto';
        Object.assign(document.body.style, { position: 'fixed', top: `-${scrollY}px`, width: '100%', overflow: 'hidden' });
      }
      trigger = button;
      phone = figure;
      start = null;
      showMedia();
      dialog.showModal();
      close.focus({ preventScroll: true });
    });
  });
  close.addEventListener('click', () => dialog.close());
  dialog.addEventListener('close', () => {
    if (dialog.open || !trigger) return;
    const returnFocus = trigger;
    trigger = null;
    phone = null;
    clearMedia();
    if (bodyStyle === null) document.body.removeAttribute('style');
    else document.body.setAttribute('style', bodyStyle);
    window.scrollTo(0, scrollY);
    document.documentElement.style.scrollBehavior = rootBehavior;
    start = null;
    returnFocus.focus({ preventScroll: true });
  });
  // Native modal focus navigation includes the playback control.
  dialog.addEventListener('pointerdown', event => {
    if (event.target.closest('button')) { start = null; return; }
    start = { x: event.clientX, y: event.clientY, backdrop: event.target === dialog };
    dialog.setPointerCapture(event.pointerId);
  });
  dialog.addEventListener('pointerup', event => {
    if (!start) return;
    const dx = event.clientX - start.x, dy = event.clientY - start.y;
    if ((event.target === dialog && start.backdrop && Math.hypot(dx, dy) < 12) || (dy > 80 && dy > Math.abs(dx) * 1.5)) dialog.close();
    start = null;
  });
  dialog.addEventListener('pointercancel', () => { start = null; });
  motion.addEventListener('change', () => { if (dialog.open) showMedia(); });

})();
