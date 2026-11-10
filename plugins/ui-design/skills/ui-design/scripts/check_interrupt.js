#!/usr/bin/env node
/*
 * check_interrupt.js — the four interruption tests for one open/close transition (needs Playwright).
 *
 *   node check_interrupt.js <url-or-html-file> \
 *     --open   "<css of the trigger that opens it>" \
 *     --target "<css of the element that animates (the sheet, the panel)>" \
 *     [--close  "key:Escape" | "<css of a close control>"]     default key:Escape
 *     [--reopen "<css to activate while it is closing>"]        default: tap where --open was, as a user would
 *     [--other  "<css of a second trigger>"]                    enables test 1
 *     [--drag   "<css to press>" --drag-by "0,240"]             enables test 3 (dx,dy in px)
 *     [--mid 160] [--width 1280] [--height 800]
 *     [--touch true]     phone viewport (390x844) and touch taps instead of mouse clicks; test 3 is skipped
 *
 * Tests:
 *   1 interrupt tap   open A, start closing, activate another trigger: it must respond before the close finishes
 *   2 reverse         start closing, activate open again: the target turns around without vanishing or jumping
 *   3 drag reversal   press and drag, then drag back: the target follows the pointer in both directions
 *   4 rapid taps      alternate open/close 20 times fast, then 21 times: the end state matches the last tap and stays
 *
 * It records the target's rect on every animation frame and reports the largest isolated
 * single-frame jump (a frame whose movement is several times its neighbours'). These are
 * heuristics on a generic page: a pass means no obvious lock or jump was seen, not that the
 * motion feels right. Run it, then also try the transition by hand with slow motion on.
 * Exit code 1 when a test fails; a test that cannot be run is reported as "skipped".
 */
const path = require('path');

function args(argv) {
  const o = { _: [] };
  for (let i = 0; i < argv.length; i++) { if (argv[i].startsWith('--')) { o[argv[i].slice(2)] = argv[i + 1]; i++; } else o._.push(argv[i]); }
  return o;
}

(async () => {
  const a = args(process.argv.slice(2));
  if (!a._[0] || !a.open || !a.target) { console.error('usage: node check_interrupt.js <url> --open <css> --target <css> [--close key:Escape|<css>] [--reopen <css>] [--other <css>] [--drag <css> --drag-by dx,dy]'); process.exit(2); }
  let chromium;
  try { ({ chromium } = require('playwright')); } catch (e) { console.error('Playwright is not installed. Run the four tests by hand (see references/motion.md).'); process.exit(2); }
  const url = /^https?:|^file:/.test(a._[0]) ? a._[0] : 'file://' + path.resolve(a._[0]);
  const mid = Number(a.mid || 160), closeSpec = a.close || 'key:Escape', touch = !!a.touch && a.touch !== 'false';
  const browser = await chromium.launch();
  const viewport = { width: Number(a.width || (touch ? 390 : 1280)), height: Number(a.height || (touch ? 844 : 800)) };
  const page = await (await browser.newContext(touch ? { viewport, hasTouch: true, isMobile: true } : { viewport })).newPage();
  const tap = (x, y) => (touch ? page.touchscreen.tap(x, y) : page.mouse.click(x, y));
  const errors = []; page.on('pageerror', e => errors.push(e.message));
  await page.goto(url); await page.waitForTimeout(700);

  await page.evaluate(sel => {
    window.__ci = { rec: null,
      rect() { const el = document.querySelector(sel); if (!el) return null; const s = getComputedStyle(el), b = el.getBoundingClientRect();
        if (s.display === 'none' || s.visibility === 'hidden' || +s.opacity < 0.02 || b.width < 1 || b.height < 1) return null;
        return [b.x, b.y, b.width, b.height]; },
      start() { const rec = this.rec = []; const f = () => { if (this.rec !== rec) return; rec.push([performance.now(), this.rect()]); requestAnimationFrame(f); }; requestAnimationFrame(f); },
      stop() { const r = this.rec; this.rec = null; return r; } };
  }, a.target);
  const rect = () => page.evaluate(() => window.__ci.rect());
  const area = r => (r ? r[2] * r[3] : 0);
  const wait = ms => page.waitForTimeout(ms);
  /* Find a point inside `sel` that is actually hit-testable right now (it may be partly covered). */
  const pointIn = (sel, tries = 20) => page.evaluate(async ([s, n]) => {
    for (let i = 0; i < n; i++) {
      const el = document.querySelector(s);
      if (el) { el.scrollIntoViewIfNeeded && i === 0 && el.scrollIntoViewIfNeeded(); const b = el.getBoundingClientRect();
        for (const [fx, fy] of [[.5, .5], [.85, .85], [.15, .85], [.85, .15], [.15, .15], [.5, .9], [.5, .1]]) {
          const x = b.left + b.width * fx, y = b.top + b.height * fy, hit = document.elementFromPoint(x, y);
          if (hit && (hit === el || el.contains(hit))) return [x, y]; } }
      await new Promise(r => requestAnimationFrame(r));
    }
    return null;
  }, [sel, tries]);
  const act = async (spec, tries) => {
    if (Array.isArray(spec)) { await tap(spec[0], spec[1]); return true; }   /* fixed point: tap there whatever is on top */
    if (spec.startsWith('key:')) { await page.keyboard.press(spec.slice(4)); return true; }
    const p = await pointIn(spec, tries); if (!p) return false;
    await tap(p[0], p[1]); return true;
  };
  const settle = async (max = 2500) => { let prev = JSON.stringify(await rect()), still = 0;
    for (let t = 0; t < max; t += 60) { await wait(60); const cur = JSON.stringify(await rect()); still = cur === prev ? still + 1 : 0; prev = cur; if (still >= 4) return true; } return false; };
  const jump = rec => { /* largest isolated single-frame movement */
    const f = rec.filter(x => x[1]); let worst = 0;
    const d = []; for (let i = 1; i < f.length; i++) { const dt = Math.max(1, f[i][0] - f[i - 1][0]);
      const px = Math.max(...[0, 1, 2, 3].map(k => Math.abs(f[i][1][k] - f[i - 1][1][k]))); d.push({ px, sp: px / dt }); }
    for (let i = 1; i < d.length - 1; i++) { const nb = Math.max(d[i - 1].sp, d[i + 1].sp, 0.05); if (d[i].px > 24 && d[i].sp > 3.5 * nb) worst = Math.max(worst, Math.round(d[i].px)); }
    return worst; };
  const vanished = rec => rec.some(x => !x[1]);
  const out = []; let failed = false;
  const say = (n, name, status, detail) => { out.push({ test: n, name, status, detail }); if (status === 'FAIL') failed = true; console.log(`${n} ${name.padEnd(14)} ${status.padEnd(7)} ${detail}`); };
  const reset = async () => { if (await rect() && area(await rect()) > closedArea * 1.2 + 4) { await act(closeSpec); } await settle(); };

  const closed = await rect(); const closedArea = area(closed);
  const openPoint = await pointIn(a.open);
  if (!openPoint) { console.error('could not activate --open'); process.exit(2); }
  const reopen = a.reopen || openPoint;   /* by default, tap where the trigger was: that is what a user does */
  await act(openPoint);
  await settle(); const open = await rect(); const openArea = area(open);
  if (!open || openArea <= closedArea * 1.2) { console.error('--target did not become visibly larger after --open; check the selectors'); process.exit(2); }
  const isOpen = r => area(r) > closedArea + (openArea - closedArea) * 0.85;
  const isClosed = r => area(r) < closedArea + (openArea - closedArea) * 0.1;

  /* 1 interrupt tap */
  if (a.other) {
    await act(closeSpec); await wait(mid);
    await page.evaluate(() => window.__ci.start());
    const ok = await act(a.other, 30); const t0 = Date.now();
    await settle(); const rec = await page.evaluate(() => window.__ci.stop()); const end = await rect();
    if (!ok) say(1, 'interrupt tap', 'skipped', 'the --other trigger stayed covered while the target was closing');
    else if (vanished(rec)) say(1, 'interrupt tap', 'FAIL', 'the target finished closing before the other trigger took effect (input was not accepted mid-flight)');
    else if (!isOpen(end)) say(1, 'interrupt tap', 'FAIL', 'the other trigger did not open the target');
    else say(1, 'interrupt tap', jump(rec) ? 'FAIL' : 'pass', jump(rec) ? `opened, but with a ${jump(rec)}px single-frame jump` : `responded mid-close and settled open in ${Date.now() - t0}ms, no jump`);
    await reset();
    await act(a.open); await settle();
  } else say(1, 'interrupt tap', 'skipped', 'pass --other to run');

  /* 2 reverse */
  {
    if (!isOpen(await rect())) { await act(a.open); await settle(); }
    await page.evaluate(() => window.__ci.start());
    await act(closeSpec); await wait(mid);
    const midRect = await rect(); const ok = await act(reopen, 30);
    await settle(); const rec = await page.evaluate(() => window.__ci.stop()); const end = await rect();
    if (!ok) say(2, 'reverse', 'skipped', 'could not activate --reopen while closing');
    else if (!midRect || isClosed(midRect)) say(2, 'reverse', 'skipped', `the close finished within ${mid}ms; lower --mid`);
    else if (vanished(rec) || !isOpen(end)) say(2, 'reverse', 'FAIL', 'did not turn around: the close ran to the end or the reopen was ignored');
    else say(2, 'reverse', jump(rec) ? 'FAIL' : 'pass', jump(rec) ? `turned around with a ${jump(rec)}px single-frame jump` : 'turned around mid-close from its current position, no jump');
  }

  /* 3 drag reversal */
  if (a.drag && !touch) {
    const [dx, dy] = (a['drag-by'] || '0,240').split(',').map(Number);
    if (!isOpen(await rect())) { await act(a.open); await settle(); }
    const p = await pointIn(a.drag);
    if (!p) say(3, 'drag reversal', 'skipped', 'could not find a free point on --drag');
    else {
      const r0 = await rect(); const n = Math.hypot(dx, dy) || 1, ux = dx / n, uy = dy / n;
      const prog = r => (r ? (r[0] + r[2] / 2 - (r0[0] + r0[2] / 2)) * ux + (r[1] + r[3] / 2 - (r0[1] + r0[3] / 2)) * uy : NaN);
      const ext = r => (r ? r[2] * r[3] : 0);
      await page.mouse.move(p[0], p[1]); await page.mouse.down();
      await page.mouse.move(p[0] + ux * 16, p[1] + uy * 16, { steps: 2 });
      await page.mouse.move(p[0] + dx, p[1] + dy, { steps: 8 }); await wait(40); const r1 = await rect();
      await page.mouse.move(p[0] + dx * 0.35, p[1] + dy * 0.35, { steps: 8 }); await wait(40); const r2 = await rect();
      await page.mouse.up(); await settle();
      const moved1 = Math.abs(prog(r1)) > 4 || Math.abs(ext(r1) - ext(r0)) > ext(r0) * 0.02;
      const back = Math.abs(prog(r2)) < Math.abs(prog(r1)) - 2 || Math.abs(ext(r2) - ext(r0)) < Math.abs(ext(r1) - ext(r0)) - ext(r0) * 0.01;
      if (!r1 || !r2) say(3, 'drag reversal', 'FAIL', 'the target disappeared while the pointer was still down');
      else if (!moved1) say(3, 'drag reversal', 'FAIL', 'the target did not move with the drag');
      else if (!back) say(3, 'drag reversal', 'FAIL', 'the target did not follow the pointer back (an animation took over mid-drag)');
      else say(3, 'drag reversal', 'pass', 'followed the pointer out and back while held');
      await reset();
    }
  } else say(3, 'drag reversal', 'skipped', touch ? 'not run in touch mode; run once without --touch' : 'pass --drag (and --drag-by) to run');

  /* 4 rapid taps */
  {
    await reset();
    const hammer = async n => { for (let i = 0; i < n; i++) { if (i % 2 === 0) await act(reopen, 1); else await act(closeSpec, 1); await wait(30); }
      const settled = await settle(4000); const r1 = await rect(); await wait(1200); const r2 = await rect();
      return { settled, stable: JSON.stringify(r1) === JSON.stringify(r2), end: r2 }; };
    const even = await hammer(20);
    let odd = null; if (even.settled && even.stable && isClosed(even.end)) odd = await hammer(21);
    if (!even.settled || (odd && !odd.settled)) say(4, 'rapid taps', 'FAIL', 'still moving 4s after the last tap (queued animations?)');
    else if (!even.stable || (odd && !odd.stable)) say(4, 'rapid taps', 'FAIL', 'moved again after settling (something replayed later)');
    else if (!isClosed(even.end)) say(4, 'rapid taps', 'FAIL', '20 taps ending in close, but the target is not closed');
    else if (!isOpen(odd.end)) say(4, 'rapid taps', 'FAIL', '21 taps ending in open, but the target is not open (the last tap was lost)');
    else say(4, 'rapid taps', 'pass', '20 taps ended closed and 21 taps ended open, each matching the last tap, and stayed still');
  }

  if (errors.length) { failed = true; console.log('uncaught errors:', errors.slice(0, 5)); }
  await browser.close();
  process.exit(failed ? 1 : 0);
})();
