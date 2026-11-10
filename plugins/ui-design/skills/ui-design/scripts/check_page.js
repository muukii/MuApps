#!/usr/bin/env node
/*
 * check_page.js — measurable review-gate checks for a web prototype (needs Playwright).
 *
 *   node check_page.js <url-or-html-file> [--widths 390,1280] [--min-target 40] [--out <dir>]
 *                       [--scale 4,8,12,16,24,32,48,64,96]
 *
 * Per width it reports:
 *   - console errors and uncaught exceptions                      (hard failure)
 *   - horizontal overflow of the page                             (hard failure)
 *   - distinct text sizes visible in the first viewport, limit 3  (hard failure)
 *   - interactive targets smaller than --min-target               (listed)
 *   - padding / gap / radius values that are not multiples of 4   (listed)
 *   - padding / gap values that are not on --scale, when given     (listed)
 *   - nested radii that are not concentric (inner = outer - inset) (listed)
 *   - frames per second while idle (headless software rendering is slow; compare, do not trust)
 * With --out it also saves light and dark screenshots to look at.
 *
 * Anything inside an element marked `data-debug` (dials, readouts, contact sheets) is ignored.
 * Exit code is 1 when a hard failure is found. A pass here is not a design review: it cannot
 * see hierarchy, colour or taste. Look at the screenshots.
 */
const path = require('path');
const fs = require('fs');

function args(argv) {
  const o = { _: [] };
  for (let i = 0; i < argv.length; i++) {
    if (argv[i].startsWith('--')) { o[argv[i].slice(2)] = argv[i + 1]; i++; } else o._.push(argv[i]);
  }
  return o;
}

(async () => {
  const a = args(process.argv.slice(2));
  if (!a._[0]) { console.error('usage: node check_page.js <url-or-html-file> [--widths 390,1280] [--min-target 40] [--out dir]'); process.exit(2); }
  let chromium;
  try { ({ chromium } = require('playwright')); } catch (e) { console.error('Playwright is not installed. Run the checks by hand (see references/review-gate.md).'); process.exit(2); }
  const url = /^https?:|^file:/.test(a._[0]) ? a._[0] : 'file://' + path.resolve(a._[0]);
  const widths = (a.widths || '390,1280').split(',').map(Number);
  const minTarget = Number(a['min-target'] || 40);
  const scale = a.scale ? a.scale.split(',').map(Number) : null;
  if (a.out) fs.mkdirSync(a.out, { recursive: true });
  const browser = await chromium.launch();
  const report = { url, results: [] };
  let hard = false;

  for (const width of widths) {
    const height = width < 760 ? 844 : 800;
    const ctx = await browser.newContext({ viewport: { width, height }, colorScheme: 'light' });
    const page = await ctx.newPage();
    const errors = [];
    page.on('console', m => { if (m.type() === 'error') errors.push(m.text()); });
    page.on('pageerror', e => errors.push('uncaught: ' + e.message));
    await page.goto(url);
    await page.waitForTimeout(800);
    const r = await page.evaluate(([minT, scale]) => {
      const skip = el => !!el.closest('[data-debug]');
      const visible = el => { const s = getComputedStyle(el); const b = el.getBoundingClientRect();
        return s.visibility !== 'hidden' && s.display !== 'none' && +s.opacity > 0.05 && b.width > 0 && b.height > 0; };
      const sizes = {}, offGrid = {}, small = [], offScale = {}, radii = [];
      const tag = el => el.tagName.toLowerCase() + (el.id ? '#' + el.id : el.className && typeof el.className === 'string' ? '.' + el.className.split(' ')[0] : '');
      for (const el of document.body.querySelectorAll('*')) {
        if (skip(el) || !visible(el)) continue;
        const b = el.getBoundingClientRect(), s = getComputedStyle(el);
        const inView = b.bottom > 0 && b.top < innerHeight;
        if (inView && [...el.childNodes].some(n => n.nodeType === 3 && n.textContent.trim())) {
          const k = s.fontSize; (sizes[k] = sizes[k] || []).push((el.textContent || '').trim().slice(0, 32));
        }
        for (const p of ['paddingTop', 'paddingRight', 'paddingBottom', 'paddingLeft', 'rowGap', 'columnGap',
          'borderTopLeftRadius', 'borderTopRightRadius', 'borderBottomLeftRadius', 'borderBottomRightRadius']) {
          const m = /^(-?[\d.]+)px$/.exec(s[p]); if (!m) continue;
          const v = parseFloat(m[1]);
          if (scale && v > 0 && v < 400 && !/Radius/.test(p) && !scale.includes(Math.round(v * 100) / 100)) {
            const key = p.replace(/Top|Right|Bottom|Left/g, '') + ' ' + v + 'px'; offScale[key] = offScale[key] || tag(el);
          }
          if (v > 0 && v < 400 && Math.abs(v / 4 - Math.round(v / 4)) > 0.01) {
            const key = p.replace(/Top|Right|Bottom|Left/g, '') + ' ' + v + 'px';
            offGrid[key] = offGrid[key] || (el.tagName.toLowerCase() + (el.className && typeof el.className === 'string' ? '.' + el.className.split(' ')[0] : ''));
          }
        }
        /* concentric radii: a rounded box tucked into the corner of a rounded ancestor should use outer - inset */
        const rin = parseFloat(s.borderTopLeftRadius);
        if (rin > 0 && rin < 400 && radii.length < 12) {
          let anc = el.parentElement;
          while (anc && !(parseFloat(getComputedStyle(anc).borderTopLeftRadius) > 0)) anc = anc.parentElement;
          if (anc && !skip(anc)) {
            const rout = parseFloat(getComputedStyle(anc).borderTopLeftRadius), ab = anc.getBoundingClientRect();
            const dx = b.left - ab.left, dy = b.top - ab.top;
            if (rout < 400 && dx > 0.5 && dy > 0.5 && Math.abs(dx - dy) <= 1 && dx < rout) {
              const want = Math.max(0, rout - dx);
              if (Math.abs(rin - want) > 1) radii.push(`${tag(el)} has radius ${rin} inside ${tag(anc)} (radius ${rout}, inset ${Math.round(dx * 10) / 10}): expected ${Math.round(want * 10) / 10}`);
            }
          }
        }
        if (el.matches('a[href],button,input,select,textarea,[role=button],[role=slider],[role=tab],[tabindex]:not([tabindex="-1"])')) {
          if (b.width < minT || b.height < minT) small.push(`${el.tagName.toLowerCase()}${el.id ? '#' + el.id : ''} ${Math.round(b.width)}×${Math.round(b.height)} "${(el.getAttribute('aria-label') || el.textContent || '').trim().slice(0, 24)}"`);
        }
      }
      return { overflow: document.scrollingElement.scrollWidth - document.documentElement.clientWidth, sizes, offGrid, small, offScale, radii: [...new Set(radii)] };
    }, [minTarget, scale]);
    const fps = await page.evaluate(() => new Promise(res => { let n = 0; const t0 = performance.now();
      const f = () => { n++; if (performance.now() - t0 < 1500) requestAnimationFrame(f); else res(Math.round(n / 1.5)); }; requestAnimationFrame(f); }));
    if (a.out) {
      await page.screenshot({ path: path.join(a.out, `w${width}-light.png`) });
      await page.emulateMedia({ colorScheme: 'dark' }); await page.waitForTimeout(200);
      await page.screenshot({ path: path.join(a.out, `w${width}-dark.png`) });
    }
    await ctx.close();
    const sizeList = Object.keys(r.sizes).sort((x, y) => parseFloat(y) - parseFloat(x));
    const res = { width, consoleErrors: errors, overflowPx: Math.max(0, r.overflow), textSizesInFirstViewport: sizeList,
      textSizeExamples: Object.fromEntries(sizeList.map(k => [k, r.sizes[k][0]])), smallTargets: r.small.slice(0, 12), offGridValues: r.offGrid, offScaleValues: r.offScale, nonConcentricRadii: r.radii, idleFps: fps };
    report.results.push(res);
    const fails = [];
    if (errors.length) fails.push(`${errors.length} console error(s)`);
    if (res.overflowPx > 0) fails.push(`horizontal overflow ${res.overflowPx}px`);
    if (sizeList.length > 3) fails.push(`${sizeList.length} text sizes in the first viewport (${sizeList.join(', ')})`);
    if (fails.length) hard = true;
    console.log(`\n== ${width}px: ${fails.length ? 'FAIL — ' + fails.join('; ') : 'ok'}`);
    console.log(`   text sizes: ${sizeList.map(k => `${k} ("${res.textSizeExamples[k]}")`).join(', ') || 'none'}`);
    console.log(`   targets under ${minTarget}px: ${res.smallTargets.length ? '\n     ' + res.smallTargets.join('\n     ') : 'none'}`);
    const og = Object.entries(r.offGrid);
    console.log(`   values off the 4pt grid: ${og.length ? og.slice(0, 12).map(([k, v]) => `${k} (${v})`).join(', ') : 'none'}`);
    if (scale) { const os = Object.entries(r.offScale); console.log(`   values off the spacing scale: ${os.length ? os.slice(0, 12).map(([k, v]) => `${k} (${v})`).join(', ') : 'none'}`); }
    console.log(`   nested radii not concentric: ${r.radii.length ? '\n     ' + r.radii.join('\n     ') : 'none'}`);
    console.log(`   idle fps: ${fps}`);
    if (errors.length) console.log('   errors:\n     ' + errors.slice(0, 6).join('\n     '));
  }
  await browser.close();
  if (a.out) { fs.writeFileSync(path.join(a.out, 'check_page.json'), JSON.stringify(report, null, 2)); console.log(`\nscreenshots and check_page.json written to ${a.out}`); }
  process.exit(hard ? 1 : 0);
})();
