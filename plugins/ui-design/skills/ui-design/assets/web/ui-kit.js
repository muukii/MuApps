/*
 * ui-kit.js — small building blocks for interruptible web prototypes.
 * No dependencies. Include with a <script> tag (or paste inline for a single-file page);
 * everything hangs off the global `UIKit`.
 *
 *   UIKit.Spring            position / velocity / target spring; retarget at any time
 *   UIKit.VelocityTracker   release velocity from recent pointer samples
 *   UIKit.rubberBand        resistance past a bound
 *   UIKit.frameLoop         one requestAnimationFrame loop with a clamped dt and slow motion
 *   UIKit.enumerateVariants full cross product of levers, filtered by rules, shuffled by seed
 *   UIKit.createDials       debug panel: sliders for named values, toggles for structure
 */
(function (global) {
  'use strict';

  /* A spring is the whole interruptibility story: state is (x, v), every change is a new target `t`.
     Set `x` directly while dragging, set `v` on release, set `t` to retarget. Never restart it. */
  class Spring {
    constructor(x = 0) { this.x = x; this.v = 0; this.t = x; }
    /* dt in seconds; k = stiffness, c = damping. Damping ratio = c / (2 * sqrt(k)); 1 is critical. */
    step(dt, k, c) {
      const n = Math.max(1, Math.ceil(dt / 0.004)), h = dt / n;
      for (let i = 0; i < n; i++) { this.v += (-k * (this.x - this.t) - c * this.v) * h; this.x += this.v * h; }
      if (Math.abs(this.x - this.t) < 1e-4 && Math.abs(this.v) < 1e-3) { this.x = this.t; this.v = 0; }
      return this.x;
    }
    get rest() { return this.x === this.t && this.v === 0; }
    snap(x) { this.x = this.t = x; this.v = 0; }
  }

  /* Feed it pointer events during a drag; ask for the velocity (px/s) on release. */
  class VelocityTracker {
    constructor(windowMs = 90) { this.windowMs = windowMs; this.s = []; }
    reset() { this.s.length = 0; }
    push(e) { this.s.push({ t: e.timeStamp, x: e.clientX, y: e.clientY }); if (this.s.length > 10) this.s.shift(); }
    velocity() {
      const s = this.s; if (s.length < 2) return { x: 0, y: 0 };
      const b = s[s.length - 1]; let a = s[0];
      for (const p of s) { if (b.t - p.t <= this.windowMs) { a = p; break; } }
      const dt = (b.t - a.t) / 1000;
      return dt > 0.001 ? { x: (b.x - a.x) / dt, y: (b.y - a.y) / dt } : { x: 0, y: 0 };
    }
  }

  /* Past [min, max] the value moves at `resistance` times the pointer (0.35 feels like iOS). */
  const rubberBand = (x, min, max, resistance = 0.35) =>
    x > max ? max + (x - max) * resistance : x < min ? min + (x - min) * resistance : x;

  /* One loop for the page. `fn(dt, now, realDt)`: dt is scaled by slow motion, realDt is not
     (use realDt for media time, dt for springs). Returns a stop function. */
  function frameLoop(fn, opts = {}) {
    let last = performance.now(), id = 0, alive = true;
    const tick = now => {
      if (!alive) return;
      const real = Math.min(0.05, (now - last) / 1000); last = now;
      fn(real * (opts.slow && opts.slow() ? 0.2 : 1), now, real);
      id = requestAnimationFrame(tick);
    };
    id = requestAnimationFrame(tick);
    return () => { alive = false; cancelAnimationFrame(id); };
  }

  /* levers: { name: [values] }.  rules: [[reason, v => true when v is ILLEGAL], ...].
     Returns { legal: [variant], rejected: [{ reason, count }], total }. `legal` is shuffled with a
     fixed seed so the order carries no ranking and is stable between runs. */
  function enumerateVariants(levers, rules = [], seed = 1) {
    const keys = Object.keys(levers); let all = [{}];
    for (const k of keys) all = all.flatMap(v => levers[k].map(val => Object.assign({}, v, { [k]: val })));
    const counts = rules.map(() => 0), legal = [];
    for (const v of all) { const bad = rules.findIndex(r => r[1](v)); if (bad >= 0) counts[bad]++; else legal.push(v); }
    let s = (Math.abs(seed) % 2147483646) + 1; const rnd = () => (s = (s * 16807) % 2147483647) / 2147483647;
    for (let i = legal.length - 1; i > 0; i--) { const j = Math.floor(rnd() * (i + 1)); [legal[i], legal[j]] = [legal[j], legal[i]]; }
    return { legal, rejected: rules.map((r, i) => ({ reason: r[0], count: counts[i] })), total: all.length };
  }
  const variantLabel = v => Object.values(v).map(x => (x === true ? 'on' : x === false ? 'off' : x)).join(' · ');

  /* Debug panel. Never ship it: mount it only in the playground.
       const dials = UIKit.createDials({
         storageKey: 'myproto',
         defs: [ ['Sheet', 'sheetK', 'Spring stiffness', 60, 600, 10, 260], ... ],   // group, key, label, min, max, step, default
         toggles: [ ['grid', 'Column grid'], ['hit', 'Hit areas'], ['state', 'State readout'], ['slow', 'Slow motion'] ],
         actions: [ ['Contact sheet', () => openContactSheet()] ],
         onChange: (values, toggles) => applyToPage(values, toggles),
       });
       dials.values.sheetK   // read live inside the frame loop
       dials.toggles.slow
       dials.readout('sheet opening p=0.42 v=3.1')   // shown while the `state` toggle is on
     The panel is marked data-debug so the check scripts ignore it. */
  function createDials(cfg) {
    const store = {
      get(k, d) { try { const v = localStorage.getItem(k); return v == null ? d : JSON.parse(v); } catch (e) { return d; } },
      set(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); } catch (e) {} }
    };
    const key = cfg.storageKey || 'uikit';
    const defaults = Object.fromEntries(cfg.defs.map(d => [d[1], d[6]]));
    const values = Object.assign({}, defaults, store.get(key + '.dials', {}));
    const toggles = Object.assign(Object.fromEntries((cfg.toggles || []).map(t => [t[0], false])), store.get(key + '.toggles', {}));
    const css = 'position:fixed;right:max(16px,env(safe-area-inset-right,0px));bottom:max(16px,env(safe-area-inset-bottom,0px));z-index:2147483000;' +
      'width:min(320px,calc(100vw - 32px));max-height:min(70vh,640px);overflow-y:auto;padding:16px;border-radius:16px;display:grid;gap:12px;' +
      'font:12px/16px system-ui,sans-serif;background:var(--surface,Canvas);color:var(--fg,CanvasText);box-shadow:0 24px 64px -16px rgba(0,0,0,.35),0 0 0 1px rgba(128,128,128,.3)';
    const el = document.createElement('aside');
    el.setAttribute('data-debug', ''); el.setAttribute('aria-label', 'Debug dials'); el.style.cssText = css; el.hidden = true;
    const hud = document.createElement('pre');
    hud.setAttribute('data-debug', '');
    hud.style.cssText = 'position:fixed;left:max(8px,env(safe-area-inset-left,0px));top:max(8px,env(safe-area-inset-top,0px));z-index:2147483000;margin:0;padding:8px 12px;border-radius:8px;' +
      'font:12px/16px ui-monospace,Menlo,monospace;white-space:pre;pointer-events:none;background:var(--fg,CanvasText);color:var(--surface,Canvas);opacity:.92';
    hud.hidden = true;
    const emit = () => { hud.hidden = !toggles.state; if (cfg.onChange) cfg.onChange(values, toggles); };
    const btn = 'min-height:32px;padding:0 12px;border-radius:999px;border:0;font:inherit;font-weight:600;cursor:pointer;background:rgba(128,128,128,.2);color:inherit';
    function build() {
      let h = '<div style="display:flex;gap:8px;flex-wrap:wrap">' + (cfg.actions || []).map((a, i) => `<button type="button" data-act="${i}" style="${btn}">${a[0]}</button>`).join('') +
        `<button type="button" data-act="hide" style="${btn}">Hide</button></div>`;
      if ((cfg.toggles || []).length) h += '<b style="letter-spacing:.08em;text-transform:uppercase;opacity:.6">Structure</b>' +
        cfg.toggles.map(([k, l]) => `<label style="display:flex;gap:8px;align-items:center"><input type="checkbox" id="uikit-tog-${k}" data-tog="${k}"${toggles[k] ? ' checked' : ''}>${l}</label>`).join('');
      let group = '';
      for (const [g, k, l, min, max, step] of cfg.defs) {
        if (g !== group) { h += `<b style="letter-spacing:.08em;text-transform:uppercase;opacity:.6;margin-top:8px">${g}</b>`; group = g; }
        h += `<div style="display:grid;grid-template-columns:1fr auto;gap:4px 8px"><label for="uikit-dial-${k}">${l}</label><output id="uikit-out-${k}" style="font-family:ui-monospace,monospace;opacity:.7">${values[k]}</output>` +
          `<input type="range" id="uikit-dial-${k}" data-dial="${k}" min="${min}" max="${max}" step="${step}" value="${values[k]}" style="grid-column:1/-1;width:100%;margin:0"></div>`;
      }
      h += `<div style="display:flex;gap:8px;flex-wrap:wrap"><button type="button" data-act="copy" style="${btn}">Copy values</button><button type="button" data-act="reset" style="${btn}">Reset</button></div>` +
        '<textarea data-copyout hidden readonly rows="6" style="width:100%;font:11px/14px ui-monospace,monospace" aria-label="Dial values"></textarea>';
      el.innerHTML = h;
    }
    el.addEventListener('input', e => {
      const k = e.target.dataset.dial, t = e.target.dataset.tog;
      if (k) { values[k] = parseFloat(e.target.value); el.querySelector('#uikit-out-' + k).textContent = values[k]; store.set(key + '.dials', values); }
      if (t) { toggles[t] = e.target.checked; store.set(key + '.toggles', toggles); }
      emit();
    });
    const api = {
      values, toggles, el, defaults,
      toggle() { el.hidden = !el.hidden; },
      readout(text) { if (toggles.state) hud.textContent = text; },
      json() { return JSON.stringify(values, null, 2); }
    };
    el.addEventListener('click', e => {
      const act = e.target.dataset.act; if (act == null) return;
      if (act === 'hide') api.toggle();
      else if (act === 'reset') { Object.assign(values, defaults); store.set(key + '.dials', values); build(); emit(); }
      else if (act === 'copy') {
        const out = el.querySelector('[data-copyout]'), text = api.json();
        const fallback = () => { out.hidden = false; out.value = text; out.select(); };   /* clipboard can be blocked in sandboxed frames */
        if (navigator.clipboard) navigator.clipboard.writeText(text).catch(fallback); else fallback();
      } else if (cfg.actions && cfg.actions[act]) cfg.actions[act][1]();
    });
    build(); document.body.append(el, hud); emit();
    return api;
  }

  global.UIKit = { Spring, VelocityTracker, rubberBand, frameLoop, enumerateVariants, variantLabel, createDials };
})(typeof window !== 'undefined' ? window : globalThis);
