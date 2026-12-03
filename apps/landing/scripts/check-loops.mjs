import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';

const player = new URL('../assets/js/loops.js', import.meta.url);
function setup(reduced = false) {
  const events = {};
  const motion = { matches: reduced, addEventListener(_, fn) { this.change = fn; } };
  const sources = [{ dataset: { src: '/loop.webm' }, removeAttribute() { delete this.src; } }];
  const video = {
    listeners: {}, currentTime: 0,
    addEventListener(name, fn) { this.listeners[name] = fn; },
    dispatch(name) { this.listeners[name]?.(); },
    dataset: {}, loads: 0, plays: 0, paused: true, blocked: false,
    querySelectorAll: () => sources,
    load() { this.loads++; },
    play() { this.plays++; if (this.blocked) return Promise.reject(new Error('blocked')); this.paused = false; return Promise.resolve(); },
    pause() { this.paused = true; this.dispatch('pause'); },
    removeAttribute() {},
  };
  const document = { hidden: false, querySelectorAll: () => [video], addEventListener(name, fn) { events[name] = fn; } };
  const observers = [];
  class IntersectionObserver {
    constructor(callback, options) { this.callback = callback; this.options = options; observers.push(this); }
    observe() {}
  }
  runInNewContext(readFileSync(player, 'utf8'), { document, window: { matchMedia: () => motion }, IntersectionObserver });
  const near = (value) => observers[0].callback([{ target: video, isIntersecting: value, intersectionRatio: value ? 0.1 : 0 }]);
  return { video, sources, document, events, motion, near };
}

test('loads only near view, keeps playing at low intersection, pauses offscreen', () => {
  const s = setup();
  assert.equal(s.video.loads, 0);
  assert.equal(s.sources[0].src, undefined);
  s.near(true);
  assert.equal(s.sources[0].src, '/loop.webm');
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

test('unexpected pause resumes nearby video without reloading', () => {
  const s = setup(); s.near(true);
  const plays = s.video.plays;
  s.video.pause();
  assert.equal(s.video.plays, plays + 1);
  assert.equal(s.video.paused, false);
  assert.equal(s.video.loads, 1);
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
