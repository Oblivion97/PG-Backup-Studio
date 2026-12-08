/* PG Backup Studio: browser tab icon and the launch splash screen.
 * Loaded first thing in <body> so the splash paints before the app is built. It hides once start() calls
 * pgbsSplash.ready(version) and at least MIN_MS has passed (8 s at most). A click or any key skips it.
 * Self-contained: no network, no other script needed. */
(function () {
  'use strict';
  const MIN_MS = 2600, MIN_MS_CALM = 900, MAX_MS = 8000;
  const calm = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  const t0 = Date.now();

  /* ---------------------------------------------------------------- tab icon (blue tile, database cylinder) */
  const ICON = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">'
    + '<defs><linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#3b82f6"/><stop offset="1" stop-color="#1d4ed8"/></linearGradient></defs>'
    + '<rect x="2" y="2" width="60" height="60" rx="14" fill="url(#g)"/>'
    + '<path d="M16 19v26c0 4.4 7.2 8 16 8s16-3.6 16-8V19" fill="#fff"/>'
    + '<path d="M16 28c0 4.4 7.2 8 16 8s16-3.6 16-8M16 37c0 4.4 7.2 8 16 8s16-3.6 16-8" fill="none" stroke="#93c5fd" stroke-width="2.6"/>'
    + '<ellipse cx="32" cy="19" rx="16" ry="6" fill="#bfdbfe"/></svg>';
  for (const old of document.querySelectorAll('link[rel~="icon"]')) old.remove();
  const link = document.createElement('link');
  link.rel = 'icon';
  link.type = 'image/svg+xml';
  link.href = 'data:image/svg+xml,' + encodeURIComponent(ICON);
  document.head.appendChild(link);

  /* ---------------------------------------------------------------- splash */
  const css = `
#pgbs-splash { position: fixed; inset: 0; z-index: 10000; display: grid; place-items: center; overflow: hidden;
  font: 14px/1.4 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; color: #e2e8f0; cursor: default; user-select: none;
  background: radial-gradient(900px circle at 50% 38%, #1e3a8a 0%, #0f172a 52%, #020617 100%);
  transition: opacity .55s ease, transform .55s ease; }
#pgbs-splash.out { opacity: 0; transform: scale(1.04); pointer-events: none; }
#pgbs-splash::before { content: ""; position: absolute; inset: -50%; opacity: .07;
  background-image: linear-gradient(#93c5fd 1px, transparent 1px), linear-gradient(90deg, #93c5fd 1px, transparent 1px);
  background-size: 44px 44px; animation: pgbs-drift 18s linear infinite; }
#pgbs-splash .sp-c { position: relative; display: flex; flex-direction: column; align-items: center; text-align: center; padding: 24px; }
#pgbs-splash .sp-logo { position: relative; width: 132px; height: 132px; display: grid; place-items: center; margin-bottom: 30px;
  animation: pgbs-pop .8s cubic-bezier(.2,.9,.3,1.3) both; }
#pgbs-splash .sp-ring { position: absolute; inset: 0; animation: pgbs-spin 2.4s linear infinite; }
#pgbs-splash .sp-ring circle { fill: none; stroke-width: 3; stroke-linecap: round; }
#pgbs-splash .sp-tile { width: 92px; height: 92px; border-radius: 24px; display: grid; place-items: center;
  background: linear-gradient(160deg, #3b82f6, #1d4ed8); box-shadow: 0 18px 50px rgba(37,99,235,.55), inset 0 1px 0 rgba(255,255,255,.25);
  animation: pgbs-glow 2.4s ease-in-out infinite; }
#pgbs-splash .sp-disc { animation: pgbs-drop .55s cubic-bezier(.2,.9,.3,1.2) both; }
#pgbs-splash .sp-title { margin: 0; font-size: clamp(26px, 4.4vw, 40px); font-weight: 750; letter-spacing: .22em; color: #f8fafc;
  white-space: nowrap; text-shadow: 0 4px 24px rgba(59,130,246,.45); }
#pgbs-splash .sp-title span { display: inline-block; animation: pgbs-rise .6s cubic-bezier(.2,.8,.3,1) both; }
#pgbs-splash .sp-title .pg { color: #93c5fd; }
#pgbs-splash .sp-tag { margin-top: 8px; color: #94a3b8; font-size: 13px; letter-spacing: .08em; animation: pgbs-fade .6s ease 1.1s both; }
#pgbs-splash .sp-by { display: flex; align-items: center; gap: 12px; margin-top: 26px; color: #cbd5e1; font-size: 13.5px;
  letter-spacing: .04em; animation: pgbs-fade .7s ease 1.4s both; }
#pgbs-splash .sp-by b { color: #fff; font-weight: 600; }
#pgbs-splash .sp-by i { width: 34px; height: 1px; background: linear-gradient(90deg, transparent, #60a5fa); }
#pgbs-splash .sp-by i:last-child { transform: scaleX(-1); }
#pgbs-splash .sp-bar { position: relative; width: 180px; height: 3px; margin-top: 34px; border-radius: 3px; overflow: hidden;
  background: rgba(148,163,184,.18); animation: pgbs-fade .5s ease 1.6s both; }
#pgbs-splash .sp-bar::after { content: ""; position: absolute; top: 0; bottom: 0; width: 40%; border-radius: 3px;
  background: linear-gradient(90deg, transparent, #60a5fa, #bfdbfe); animation: pgbs-slide 1.1s ease-in-out infinite; }
#pgbs-splash .sp-ver { position: absolute; bottom: 22px; left: 0; right: 0; text-align: center; color: #64748b; font-size: 12px;
  letter-spacing: .06em; min-height: 1em; }
@keyframes pgbs-pop { from { opacity: 0; transform: scale(.4) rotate(-12deg); } to { opacity: 1; transform: none; } }
@keyframes pgbs-spin { to { transform: rotate(360deg); } }
@keyframes pgbs-glow { 50% { box-shadow: 0 18px 70px rgba(59,130,246,.85), inset 0 1px 0 rgba(255,255,255,.25); } }
@keyframes pgbs-drop { from { opacity: 0; transform: translateY(-14px); } to { opacity: 1; transform: none; } }
@keyframes pgbs-rise { from { opacity: 0; transform: translateY(18px); filter: blur(4px); } to { opacity: 1; transform: none; filter: none; } }
@keyframes pgbs-fade { from { opacity: 0; transform: translateY(6px); } to { opacity: 1; transform: none; } }
@keyframes pgbs-slide { from { left: -40%; } to { left: 100%; } }
@keyframes pgbs-drift { to { transform: translate(44px, 44px); } }
@media (prefers-reduced-motion: reduce) { #pgbs-splash, #pgbs-splash * , #pgbs-splash::before { animation: none !important; transition: opacity .2s !important; } }
`;
  const style = document.createElement('style');
  style.textContent = css;
  document.head.appendChild(style);

  // DOM built node by node: the app never parses HTML from strings (decision 008)
  const SVG = 'http://www.w3.org/2000/svg';
  function node(ns, tag, attrs, kids) {
    const n = ns ? document.createElementNS(ns, tag) : document.createElement(tag);
    for (const [k, v] of Object.entries(attrs || {})) n.setAttribute(k, v);
    for (const kid of kids || []) if (kid) n.appendChild(typeof kid === 'string' ? document.createTextNode(kid) : kid);
    return n;
  }
  const h = (tag, attrs, kids) => node(null, tag, attrs, kids);
  const s = (tag, attrs, kids) => node(SVG, tag, attrs, kids);

  // the database cylinder: three discs drop in one after another (bottom first); a blue band marks each joint
  const disc = (y, delay, band, lid) => s('g', { class: 'sp-disc', style: `animation-delay:${delay}s` }, [
    s('path', { d: `M14 ${y}v10c0 4 8 7 18 7s18-3 18-7v-10z`, fill: '#fff' }),
    band ? s('path', { d: `M14 ${y + 10}c0 4 8 7 18 7s18-3 18-7`, fill: 'none', stroke: '#93c5fd', 'stroke-width': '2.4' }) : null,
    lid ? s('ellipse', { cx: '32', cy: String(y), rx: '18', ry: '7', fill: '#bfdbfe' }) : null]);
  const title = 'PG BACKUP STUDIO'.split('').map((ch, i) => h('span',
    { class: i < 2 ? 'pg' : '', style: `animation-delay:${(0.45 + i * 0.045).toFixed(3)}s` }, [ch === ' ' ? ' ' : ch]));
  const ring = s('svg', { class: 'sp-ring', viewBox: '0 0 132 132', 'aria-hidden': 'true' }, [
    s('defs', null, [s('linearGradient', { id: 'pgbs-rg', x1: '0', y1: '0', x2: '1', y2: '1' }, [
      s('stop', { offset: '0', 'stop-color': '#dbeafe' }), s('stop', { offset: '1', 'stop-color': '#3b82f6', 'stop-opacity': '.15' })])]),
    s('circle', { cx: '66', cy: '66', r: '62', stroke: 'rgba(148,163,184,.14)' }),
    s('circle', { cx: '66', cy: '66', r: '62', stroke: 'url(#pgbs-rg)', 'stroke-dasharray': '170 400', 'stroke-width': '4' })]);
  const cylinder = s('svg', { width: '56', height: '56', viewBox: '0 0 64 64', 'aria-hidden': 'true' },
    [disc(40, 0.55, false, false), disc(28, 0.75, true, false), disc(16, 0.95, true, true)]);
  const ver = h('div', { class: 'sp-ver' });
  const root = h('div', { id: 'pgbs-splash', role: 'status', 'aria-label': 'PG Backup Studio by H M Mahmudul Hasan is starting' }, [
    h('div', { class: 'sp-c' }, [
      h('div', { class: 'sp-logo' }, [ring, h('div', { class: 'sp-tile' }, [cylinder])]),
      h('h1', { class: 'sp-title', 'aria-hidden': 'true' }, title),
      h('div', { class: 'sp-tag' }, ['PostgreSQL backup & restore']),
      h('div', { class: 'sp-by' }, [h('i'), h('span', null, ['by ', h('b', null, ['H M Mahmudul Hasan'])]), h('i')]),
      h('div', { class: 'sp-bar', 'aria-hidden': 'true' })]),
    ver]);
  document.body.appendChild(root);

  let ready = false, gone = false;
  function hide() {
    if (gone) return;
    gone = true;
    root.classList.add('out');
    setTimeout(() => { root.remove(); style.remove(); }, 600);
    document.removeEventListener('keydown', hide, true);
  }
  function hideWhenDue() {
    const due = (calm ? MIN_MS_CALM : MIN_MS) - (Date.now() - t0);
    setTimeout(hide, Math.max(0, due));
  }
  root.addEventListener('click', hide);
  document.addEventListener('keydown', hide, true);
  setTimeout(hide, MAX_MS);

  window.pgbsSplash = {
    /** The app is built: show the version, then fade out once the splash has been seen for MIN_MS. */
    ready(version) {
      if (ready) return;
      ready = true;
      if (version) ver.textContent = `Version ${version}`;
      hideWhenDue();
    },
  };
}());
