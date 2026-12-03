(() => {
  'use strict';
  const videos = [...document.querySelectorAll('video.app-loop')];
  if (!videos.length) return;
  const motion = window.matchMedia('(prefers-reduced-motion: reduce)');
  const nearby = new Set();
  const loaded = new Set();
  const blocked = new Set();
  const expectedPauses = new WeakSet();

  function pause(video) {
    if (!video.paused) expectedPauses.add(video);
    video.pause();
  }

  function play(video) {
    // p13-s1: the native how carousel gates inactive mobile cards only.
    if (video.dataset.loopInactive === 'true' || motion.matches || document.hidden || !nearby.has(video)) return;
    if (!loaded.has(video)) {
      video.querySelectorAll('source[data-src]').forEach(source => { source.src = source.dataset.src; });
      video.muted = true;
      video.load();
      loaded.add(video);
    }
    const attempt = video.play();
    if (attempt) attempt.then(() => { blocked.delete(video); }).catch(() => {
      if (!motion.matches && !document.hidden && nearby.has(video)) blocked.add(video);
    });
  }

  // The expanded viewport warms playback before the phone scrolls into view.
  // Never pause at the 35% threshold: even a sliver of visible video keeps moving.
  const observer = new IntersectionObserver(entries => {
    entries.forEach(({ target, isIntersecting }) => {
      if (isIntersecting) { nearby.add(target); play(target); }
      else { nearby.delete(target); blocked.delete(target); pause(target); }
    });
  }, { rootMargin: '300px', threshold: [0, 0.35] });
  videos.forEach(video => {
    video.addEventListener('ended', () => {
      video.currentTime = 0;
      play(video);
    });
    video.addEventListener('pause', () => {
      if (expectedPauses.delete(video)) return;
      play(video);
    });
    observer.observe(video);
  });

  // p13-s1: use the player's expected-pause path so pause recovery respects selection.
  document.addEventListener('ourney:how-step-change', () => {
    videos.forEach(video => {
      if (video.dataset.loopInactive === 'true') { blocked.delete(video); pause(video); }
      else if (video.dataset.loopInactive === 'false' && video.paused) play(video);
    });
  });

  document.addEventListener('visibilitychange', () => {
    if (document.hidden) videos.forEach(pause);
    else nearby.forEach(play);
  });
  function retry() { blocked.forEach(play); }
  document.addEventListener('pointerdown', retry, { passive: true });
  document.addEventListener('keydown', retry);

  motion.addEventListener('change', () => {
    if (!motion.matches) { nearby.forEach(play); return; }
    blocked.clear();
    videos.forEach(video => {
      pause(video);
      if (!loaded.delete(video)) return;
      video.querySelectorAll('source[data-src]').forEach(source => source.removeAttribute('src'));
      video.removeAttribute('src');
      video.load(); // Restore the poster and cancel any outstanding media request.
    });
  });
})();
