import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';

const player = new URL('../assets/js/loops.js', import.meta.url);
function setup(reduced = false, { dark = false, theme } = {}) {
  const events = {};
  const scheme = { matches: dark, addEventListener(_, fn) { this.change = fn; } };
  const mutations = [];
  class MutationObserver { constructor(fn) { mutations.push(fn); } observe() {} }
  const root = { dataset: theme ? { theme } : {} };
  const motion = { matches: reduced, addEventListener(_, fn) { this.change = fn; } };
  const sources = [{ dataset: { src: '/assets/loops/loop-1.v2.webm' }, removeAttribute() { delete this.src; } }];
  const button = { attrs: {}, setAttribute(k, v) { this.attrs[k] = v; }, addEventListener(_, f) { this.click = f; } };
  const video = {
    after() {}, dispatchEvent(event) { this.dispatch(event.type); },
    listeners: {}, currentTime: 0,
    addEventListener(name, fn) { this.listeners[name] = fn; },
    dispatch(name) { this.listeners[name]?.(); },
    dataset: {}, loads: 0, plays: 0, paused: true, blocked: false,
    querySelectorAll: () => sources,
    load() { this.loads++; },
    play() { this.plays++; if (this.blocked) return Promise.reject(new Error('blocked')); this.paused = false; return Promise.resolve(); },
    pause() { this.paused = true; this.dispatch('pause'); },
    attrs: { poster: '/assets/loops/loop-1.v2-poster.webp' },
    getAttribute(name) { return this.attrs[name] ?? null; },
    setAttribute(name, value) { this.attrs[name] = value; },
    removeAttribute() {},
  };
  const document = { createElement: () => button, hidden: false, documentElement: root, querySelectorAll: () => [video], addEventListener(name, fn) { events[name] = fn; } };
  const observers = [];
  class IntersectionObserver {
    constructor(callback, options) { this.callback = callback; this.options = options; observers.push(this); }
    observe() {}
  }
  runInNewContext(readFileSync(player, 'utf8'), { Event, document, window: { matchMedia: (q) => (q.includes('color-scheme') ? scheme : motion) }, IntersectionObserver, MutationObserver });
  const setTheme = (value) => { root.dataset.theme = value; mutations.forEach(fn => fn()); };
  const near = (value) => observers[0].callback([{ target: video, isIntersecting: value, intersectionRatio: value ? 0.1 : 0 }]);
  return { video, button, sources, document, events, motion, near, setTheme, scheme };
}

test('loads only near view, keeps playing at low intersection, pauses offscreen', () => {
  const s = setup();
  assert.equal(s.video.loads, 0);
  assert.equal(s.sources[0].src, undefined);
  s.near(true);
  assert.equal(s.sources[0].src, '/assets/loops/loop-1.v2.webm');
  assert.equal(s.video.paused, false);
  s.near(true);
  assert.equal(s.video.loads, 1);
  assert.equal(s.video.paused, false);
  s.near(false);
  assert.equal(s.video.paused, true);
});

test('how selection gates playback and pause recovery until the card is active again', () => {
  const s = setup();
  s.video.dataset.loopInactive = 'true';
  s.near(true);
  assert.equal(s.video.loads, 0);
  assert.equal(s.video.plays, 0);
  s.video.dataset.loopInactive = 'false';
  s.events['ourney:how-step-change']();
  assert.equal(s.video.paused, false);
  const plays = s.video.plays;
  s.video.dataset.loopInactive = 'true';
  s.events['ourney:how-step-change']();
  s.video.dispatch('pause');
  s.video.dispatch('ended');
  s.events.visibilitychange();
  assert.equal(s.video.paused, true);
  assert.equal(s.video.plays, plays);
  s.video.dataset.loopInactive = 'false';
  s.events['ourney:how-step-change']();
  assert.equal(s.video.paused, false);
  assert.equal(s.video.loads, 1);
  s.near(false);
  s.events['ourney:how-step-change']();
  assert.equal(s.video.paused, true);
});

test('reduced motion never loads or plays, including after scrolling', () => {
  const s = setup(true);
  s.near(true);
  assert.equal(s.video.loads, 0);
  assert.equal(s.video.plays, 0);
});

test('hidden tab pauses and visible tab resumes immediately', () => {
  const s = setup(); s.near(true);
  s.document.hidden = true; s.events.visibilitychange();
  assert.equal(s.video.paused, true);
  s.document.hidden = false; s.events.visibilitychange();
  assert.equal(s.video.paused, false);
});

test('blocked autoplay retries on interaction without loading distant videos', async () => {
  const s = setup(); s.video.blocked = true; s.near(true);
  await new Promise(resolve => setImmediate(resolve));
  s.video.blocked = false; s.events.pointerdown();
  assert.equal(s.video.paused, false);
  s.near(false);
  const plays = s.video.plays; s.events.keydown();
  assert.equal(s.video.plays, plays);
});

test('blocked autoplay recovers on the first touch when activation starts at release', async () => {
  const s = setup(); s.video.blocked = true; s.near(true);
  await new Promise(resolve => setImmediate(resolve));
  // A touch pointerdown has no user activation in WebKit, so this retry fails.
  s.events.pointerdown();
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(s.video.paused, true);
  // Model the trusted release/click sequence of that same first tap. Playback
  // must be requested synchronously while activation is available.
  s.video.blocked = false;
  s.events.pointerup?.();
  s.events.touchend?.();
  s.events.click?.();
  s.video.blocked = true;
  assert.equal(s.video.paused, false);
  await new Promise(resolve => setImmediate(resolve));
  s.near(false);
  const plays = s.video.plays;
  s.events.click?.();
  assert.equal(s.video.plays, plays);
});

test('changing motion preference unloads media and can restore playback', () => {
  const s = setup(); s.near(true);
  s.motion.matches = true; s.motion.change();
  assert.equal(s.video.paused, true);
  assert.equal(s.sources[0].src, undefined);
  s.motion.matches = false; s.motion.change();
  assert.equal(s.video.paused, false);
});


test('ended resets time and replays only when playback is allowed', () => {
  const s = setup(); s.near(true);
  s.video.currentTime = 8; s.video.paused = true; s.video.dispatch('ended');
  assert.equal(s.video.currentTime, 0);
  assert.equal(s.video.paused, false);
  s.near(false);
  const plays = s.video.plays;
  s.video.dispatch('ended');
  assert.equal(s.video.plays, plays);
});

test('user pause persists across scrolling, theme, visibility and step selection', () => {
  const s = setup(); s.near(true);
  const plays = s.video.plays;
  s.video.pause();
  s.near(false); s.near(true); s.setTheme('dark'); s.events.visibilitychange();
  s.events['ourney:how-step-change']();
  assert.equal(s.video.plays, plays);
  assert.equal(s.video.paused, true);
  assert.equal(s.button.attrs['aria-pressed'], 'true');
  s.button.click();
  assert.equal(s.video.paused, false);
  s.button.click();
  assert.equal(s.video.paused, true);
});

test('intentional, hidden and reduced-motion pauses never restart playback', () => {
  const s = setup(); s.near(true);
  let plays = s.video.plays;
  s.near(false);
  assert.equal(s.video.plays, plays);
  s.near(true); plays = s.video.plays;
  s.document.hidden = true; s.events.visibilitychange();
  assert.equal(s.video.plays, plays);
  s.document.hidden = false; s.events.visibilitychange(); plays = s.video.plays;
  s.motion.matches = true; s.motion.change();
  assert.equal(s.video.plays, plays);
  assert.equal(s.video.paused, true);
});

test('dark theme swaps posters and sources to the v2-dark loops, live', () => {
  const s = setup(false, { dark: true });
  assert.equal(s.video.getAttribute('poster'), '/assets/loops/loop-1.v2-dark-poster.webp');
  s.near(true);
  assert.equal(s.sources[0].src, '/assets/loops/loop-1.v2-dark.webm');
  const loads = s.video.loads;
  s.setTheme('light');
  assert.equal(s.video.getAttribute('poster'), '/assets/loops/loop-1.v2-poster.webp');
  assert.equal(s.sources[0].src, '/assets/loops/loop-1.v2.webm');
  assert.equal(s.video.loads, loads + 2);
  assert.equal(s.video.paused, false);
  s.setTheme('light');
  assert.equal(s.video.loads, loads + 2);
});

test('light theme keeps the original v2 loops', () => {
  const s = setup(false, { dark: true, theme: 'light' });
  assert.equal(s.video.getAttribute('poster'), '/assets/loops/loop-1.v2-poster.webp');
  s.near(true);
  assert.equal(s.sources[0].src, '/assets/loops/loop-1.v2.webm');
});
