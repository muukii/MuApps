// Springs, drags, variations, a contact sheet and dials for a design prototype on the web.
// The counterpart of assets/swift/DesignPlayground.swift. Copy it next to the prototype; it is
// never part of a product. A classic script with no dependencies, so the page also opens from
// disk (browsers refuse ES modules on file://) and Node can require() it to test the motion.
(function (root, factory) {
  const kit = factory();
  if (typeof module === "object" && module.exports) module.exports = kit;
  else root.DesignPlayground = kit;
})(typeof self === "undefined" ? this : self, function () {
  "use strict";

  // MARK: Springs

  /**
   * A set of numbers that move together (x, y, width, height, radius ...). The only state is
   * value, velocity and target, so any call can arrive mid-flight and nothing is queued.
   * `spring` is { duration, bounce } with SwiftUI's meaning: mass 1,
   * stiffness (2π / duration)², damping ratio 1 - bounce (or 1 / (1 + bounce) below zero).
   */
  class SpringGroup {
    constructor(values, spring) {
      this.value = { ...values };
      this.velocity = mapValues(values, () => 0);
      this.target = { ...values };
      this.spring = spring;
      this.held = false;
    }

    /** New target from wherever the values are now. Velocity is kept unless one is given. */
    to(target, spring = this.spring, velocity = {}) {
      Object.assign(this.target, target);
      Object.assign(this.velocity, velocity);
      this.spring = spring;
      this.held = false;
    }

    /** The finger owns the values: they are set exactly, with no animation. */
    hold(values) {
      Object.assign(this.value, values);
      for (const key in this.velocity) this.velocity[key] = 0;
      this.held = true;
    }

    /** Skip the motion (Reduce Motion, first layout). */
    jump(values) {
      Object.assign(this.value, values);
      Object.assign(this.target, values);
      for (const key in this.velocity) this.velocity[key] = 0;
      this.held = false;
    }

    /** Advance by `dt` seconds. The solution is exact, so the frame rate does not change it. */
    step(dt) {
      if (this.held || dt <= 0) return;
      for (const key in this.value) {
        const next = solve(this.spring, this.value[key] - this.target[key], this.velocity[key], dt);
        this.value[key] = this.target[key] + next.offset;
        this.velocity[key] = next.velocity;
      }
    }

    /** `rest` is the distance, in the values' own unit, that no longer shows. */
    settled(rest = 0.05) {
      if (this.held) return false;
      for (const key in this.value) {
        if (Math.abs(this.value[key] - this.target[key]) > rest) return false;
        if (Math.abs(this.velocity[key]) > rest * 10) return false;
      }
      return true;
    }
  }

  function solve({ duration, bounce }, offset, velocity, t) {
    const omega = (2 * Math.PI) / duration;
    const zeta = bounce >= 0 ? 1 - bounce : 1 / (1 + bounce);
    if (zeta < 0.9999) {
      const damped = omega * Math.sqrt(1 - zeta * zeta);
      const b = (velocity + zeta * omega * offset) / damped;
      const decay = Math.exp(-zeta * omega * t);
      const cos = Math.cos(damped * t);
      const sin = Math.sin(damped * t);
      return {
        offset: decay * (offset * cos + b * sin),
        velocity: decay * ((b * damped - zeta * omega * offset) * cos - (offset * damped + zeta * omega * b) * sin),
      };
    }
    if (zeta <= 1.0001) {
      const b = velocity + omega * offset;
      const decay = Math.exp(-omega * t);
      return { offset: decay * (offset + b * t), velocity: decay * (b - omega * (offset + b * t)) };
    }
    const s = omega * Math.sqrt(zeta * zeta - 1);
    const r1 = -zeta * omega + s;
    const r2 = -zeta * omega - s;
    const c1 = (velocity - r2 * offset) / (r1 - r2);
    const c2 = offset - c1;
    const e1 = c1 * Math.exp(r1 * t);
    const e2 = c2 * Math.exp(r2 * t);
    return { offset: e1 + e2, velocity: r1 * e1 + r2 * e2 };
  }

  /** How far a release at `velocity` (points per second) travels under scroll deceleration. */
  function project(velocity, decelerationRate = 0.998) {
    return ((velocity / 1000) * decelerationRate) / (1 - decelerationRate);
  }

  /** Movement past an edge: follows at first, then gives less and less, never past `limit`. */
  function rubberBand(distance, limit, resistance = 0.55) {
    const pull = Math.abs(distance) * resistance;
    return Math.sign(distance) * (1 - 1 / (pull / limit + 1)) * limit;
  }

  /** One frame loop. `speed` is the slow-motion dial. Stops when `step` returns false. */
  function createLoop(step, { speed = () => 1, request = (f) => requestAnimationFrame(f) } = {}) {
    let running = false;
    let last = null;
    const frame = (now) => {
      // A background tab resumes with one short step instead of a jump.
      const dt = last === null ? 0 : Math.min(0.064, (now - last) / 1000);
      last = now;
      if (step(dt * speed(), now) === false) {
        running = false;
        return;
      }
      request(frame);
    };
    return {
      start() {
        if (running) return;
        running = true;
        last = null;
        request(frame);
      },
    };
  }

  // MARK: Gestures

  /** Release velocity from the last 100 ms of movement. A finger that stopped has none. */
  class VelocityTracker {
    constructor() { this.samples = []; }

    add(time, x, y) {
      this.samples.push({ time, x, y });
      while (this.samples.length > 2 && time - this.samples[0].time > 100) this.samples.shift();
    }

    velocity(now) {
      const recent = this.samples.filter((s) => now - s.time <= 100);
      if (recent.length < 2) return { x: 0, y: 0 };
      const first = recent[0];
      const last = recent[recent.length - 1];
      const dt = (last.time - first.time) / 1000;
      return dt <= 0 ? { x: 0, y: 0 } : { x: (last.x - first.x) / dt, y: (last.y - first.y) / dt };
    }
  }

  /**
   * One pointer on `element`, reported in the prototype's own points: { x, y, dx, dy, vx, vy }.
   * Give the element `touch-action: none` (or pan-x / pan-y to leave one axis to the scroller).
   * `scale` is the factor the phone canvas is drawn at. `begin` runs on touch-down, before the
   * movement is known to be a drag, so it is the place to catch something in flight. Return
   * false from it to ignore the touch.
   */
  function track(element, { begin, move, end, tap, slop = 10, scale = () => 1 }) {
    let id = null;
    let origin = null;
    let dragging = false;
    let velocity = null;

    const point = (event) => {
      const box = element.getBoundingClientRect();
      return { x: (event.clientX - box.left) / scale(), y: (event.clientY - box.top) / scale() };
    };
    const info = (event) => {
      const dx = (event.clientX - origin.clientX) / scale();
      const dy = (event.clientY - origin.clientY) / scale();
      const v = velocity.velocity(event.timeStamp);
      return { x: origin.x + dx, y: origin.y + dy, dx, dy, vx: v.x, vy: v.y, dragging };
    };
    const down = (event) => {
      if (id !== null || event.button > 0) return;
      if (begin && begin(point(event), event) === false) return;
      id = event.pointerId;
      origin = { ...point(event), clientX: event.clientX, clientY: event.clientY };
      dragging = false;
      velocity = new VelocityTracker();
      velocity.add(event.timeStamp, 0, 0);
      element.setPointerCapture?.(id);
    };
    const moved = (event) => {
      if (event.pointerId !== id) return;
      const dx = (event.clientX - origin.clientX) / scale();
      const dy = (event.clientY - origin.clientY) / scale();
      velocity.add(event.timeStamp, dx, dy);
      if (!dragging && Math.hypot(dx, dy) < slop) return;
      dragging = true;
      move?.(info(event), event);
    };
    const finish = (event, cancelled) => {
      if (event.pointerId !== id) return;
      const last = info(event);
      id = null;
      if (cancelled) end?.({ ...last, vx: 0, vy: 0, cancelled: true }, event);
      else if (dragging) end?.({ ...last, cancelled: false }, event);
      else tap?.(last, event);
    };
    const up = (event) => finish(event, false);
    const cancel = (event) => finish(event, true);
    element.addEventListener("pointerdown", down);
    element.addEventListener("pointermove", moved);
    element.addEventListener("pointerup", up);
    element.addEventListener("pointercancel", cancel);
    return () => {
      element.removeEventListener("pointerdown", down);
      element.removeEventListener("pointermove", moved);
      element.removeEventListener("pointerup", up);
      element.removeEventListener("pointercancel", cancel);
    };
  }

  // MARK: Continuous corners

  const EXTENT = 1.53; // where a continuous corner starts, in radii from the corner

  /**
   * A corner of radius r the way SwiftUI's `.continuous` draws it. It starts 1.53 r from the corner,
   * not r. `along` and `down` are how far it reaches on the horizontal and the vertical edge. Each
   * edge is on its own: one too short for the full reach eases to a circular arc and leaves the
   * other alone. So the end of a capsule is round at the tip and still flows into the long sides,
   * like `Capsule()`, whose default style is continuous.
   */
  function continuousCorner(width, height, radius) {
    const r = Math.max(0, Math.min(radius, width / 2, height / 2));
    return { radius: r, along: Math.min(EXTENT * r, width / 2), down: Math.min(EXTENT * r, height / 2) };
  }

  /**
   * Half a corner of radius 1, from the 45° line to the edge y = 0, as 17 points. An arc of radius
   * 0.9, then a shoulder that takes the curvature down to zero without a step. With reach 1, an
   * edge without room to spare, it is the plain arc.
   */
  function halfCorner(reach) {
    const ease = (reach - 1) / (EXTENT - 1); // 0 circular, 1 the full curve
    const rho = 1 - 0.1 * ease * ease; // squared, so that the shoulder vanishes along with its angle
    const turn = (Math.PI / 9) * ease; // the shoulder's share of the 45°
    const centre = 1 - Math.SQRT1_2 + rho * Math.SQRT1_2; // every arc passes where the circle does
    const on = (angle) => [centre - rho * Math.sin(angle), centre - rho * Math.cos(angle)];
    const arcs = turn > 1e-3 ? 9 : 16;
    const points = Array.from({ length: arcs + 1 }, (_, i) => on(Math.PI / 4 + (turn - Math.PI / 4) * (i / arcs)));
    if (arcs === 16) return [...points.slice(0, 16), [reach, 0]];
    // A cubic whose first handle ends on the edge has no curvature at its end; the length of the
    // second one gives it the arc's curvature at its start.
    const [x0, y0] = on(turn);
    const handle = y0 / Math.sin(turn);
    const x1 = x0 + handle * Math.cos(turn);
    const x2 = x1 + (3 * handle * handle) / (2 * rho * Math.sin(turn));
    for (let i = 1; i <= 16 - arcs; i++) {
      const t = i / (16 - arcs), u = 1 - t;
      points.push([u ** 3 * x0 + 3 * u * u * t * x1 + 3 * u * t * t * x2 + t ** 3 * reach, u ** 3 * y0]);
    }
    return points;
  }

  /**
   * The outline as SVG path data, for `clip-path: path()`, canvas or SVG. A negative inset is the
   * concentric outline outside the shape, for a ring around it. Within 0.006 r of the curve
   * PaintCode published for iOS 7; a circular arc is 0.0125 r away and starts abruptly.
   */
  function continuousPath(width, height, radius, { inset = 0 } = {}) {
    // Contact sheets ask for the same few outlines over and over.
    const key = [width, height, radius, inset].map((v) => v.toFixed(2)).join();
    if (!paths.has(key)) {
      if (paths.size > 500) paths.clear();
      paths.set(key, drawPath(width, height, radius, inset));
    }
    return paths.get(key);
  }
  const paths = new Map();

  function drawPath(width, height, radius, inset) {
    const w = width - 2 * inset;
    const h = height - 2 * inset;
    const { radius: r, along, down } = continuousCorner(w, h, radius - inset);
    const quarter = r === 0 ? [[0, 0]] : [
      ...halfCorner(down / r).map(([x, y]) => [y * r, x * r]).reverse(),
      ...halfCorner(along / r).slice(1).map(([x, y]) => [x * r, y * r]),
    ]; // from the left edge to the top edge
    const back = [...quarter].reverse();
    const points = [
      ...quarter.map(([x, y]) => [x, y]),
      ...back.map(([x, y]) => [w - x, y]),
      ...quarter.map(([x, y]) => [w - x, h - y]),
      ...back.map(([x, y]) => [x, h - y]),
    ];
    return `M${points.map(([x, y]) => `${(x + inset).toFixed(2)} ${(y + inset).toFixed(2)}`).join("L")}Z`;
  }

  /**
   * How this browser draws a continuous corner: "corner-shape", else "clip-path". "round" means
   * neither works (browsers from before 2021) and corners are circular arcs. It is a limit to
   * report, not a choice.
   */
  let support = null;
  function cornerSupport() {
    const can = (name, value) => typeof CSS !== "undefined" && Boolean(CSS.supports?.(name, value));
    support ??= can("corner-shape", "superellipse(1.74)") ? "corner-shape"
      : can("clip-path", 'path("M0 0L1 0L1 1Z")') ? "clip-path" : "round";
    return support;
  }

  const drawnCorners = new WeakMap();

  /**
   * Draws `element`, `width` × `height` points, with continuous corners. Infinity is a capsule. Call
   * it again when the size or the radius changes; an unchanged call does nothing. `mode` is for tests. With corner-shape, borders, outlines and shadows
   * follow the corner. clip-path cuts shadows and outer outlines off: draw them on a wrapper.
   * corner-shape has one curve per corner, so a capsule, whose halves differ, is always clipped.
   * A line that runs parallel to the surface belongs in one drawing with it; use continuousPath.
   */
  function setCorners(element, width, height, radius, { mode = cornerSupport() } = {}) {
    const key = [mode, width.toFixed(2), height.toFixed(2), radius.toFixed(2)].join();
    if (drawnCorners.get(element) === key) return;
    drawnCorners.set(element, key);
    const { radius: r, along, down } = continuousCorner(width, height, radius);
    const native = mode === "corner-shape" && Math.abs(along - down) < 0.01 * r;
    const clip = mode !== "round" && !native && r > 0;
    // Under a clip the arc only shapes inner focus outlines, so it stays just outside the curve.
    element.style.borderRadius = `${(native ? along : clip ? 0.96 * r : r).toFixed(2)}px`;
    element.style.setProperty("corner-shape", native ? `superellipse(${curvature(along / r).toFixed(3)})` : "");
    element.style.clipPath = clip ? `path("${continuousPath(width, height, radius)}")` : "";
  }

  const followed = new WeakMap();
  const sizes = typeof ResizeObserver === "undefined" ? null : new ResizeObserver((entries) => {
    for (const { target, borderBoxSize } of entries) fitCorners(target, borderBoxSize?.[0]);
  });
  const fitCorners = (target, box) => setCorners(
    target, box?.inlineSize ?? target.offsetWidth, box?.blockSize ?? target.offsetHeight, followed.get(target));

  /**
   * For everything that CSS lays out, such as buttons and panels around the phone: gives each
   * `data-corner="12"` or `data-corner="capsule"` in `root` a continuous corner that keeps up with
   * its size. Use it in place of `border-radius`. Call it again after adding elements.
   */
  function continuousCorners(root = document) {
    for (const target of root.querySelectorAll("[data-corner]")) {
      const value = target.dataset.corner;
      followed.set(target, value === "capsule" ? Infinity : Number(value));
      fitCorners(target);
      sizes?.observe(target);
    }
  }

  /**
   * Elements that still show a circular arc: a `border-radius` that did not come from this kit, or
   * any corner in a browser that can draw nothing else. Full circles are fine. An empty list is
   * the check before hand-over; shapes drawn in canvas or SVG are for the eye.
   */
  function plainCorners(root = document) {
    return [...root.querySelectorAll("*")].filter((target) => {
      const radius = getComputedStyle(target).borderRadius || "";
      if (!/[1-9]/.test(radius)) return false;
      const drawn = drawnCorners.get(target);
      if (drawn) return drawn.startsWith("round");
      const [w, h] = [target.offsetWidth, target.offsetHeight];
      const full = radius.includes("%") ? parseFloat(radius) >= 50 : parseFloat(radius) >= w / 2;
      return !(w === h && full);
    });
  }

  /**
   * The nearest curve CSS can express, for a corner that reaches equally far on both edges: 1.74 at
   * full reach, less than 0.01 r from UIKit's. `squircle` on the same radius is 0.19 r away.
   */
  function curvature(reach) {
    if (!(reach > 0)) return 1;
    const diagonal = 0.29289 - (0.00616 * (reach - 1)) / (EXTENT - 1); // where it crosses the 45° line
    return Math.log2(Math.LN2 / -Math.log(1 - diagonal / reach));
  }

  // MARK: Variations

  /** SplitMix64, as in the Swift kit. Returns numbers in 0..<1. */
  function seededGenerator(seed) {
    const mask = (1n << 64n) - 1n;
    let state = BigInt(seed) & mask;
    return () => {
      state = (state + 0x9e3779b97f4a7c15n) & mask;
      let z = state;
      z = ((z ^ (z >> 30n)) * 0xbf58476d1ce4e5b9n) & mask;
      z = ((z ^ (z >> 27n)) * 0x94d049bb133111ebn) & mask;
      return Number((z ^ (z >> 31n)) >> 11n) / 2 ** 53;
    };
  }

  /**
   * `rules` is [{ reason, rejects(variant) }]. Every legal variant comes back shuffled with the
   * seed, so the order carries no ranking. `identity` names a resolved placement: two candidates
   * with the same identity are one layout.
   */
  function enumerate(candidates, { rules, seed, identity = JSON.stringify }) {
    const random = seededGenerator(seed);
    const result = filter(candidates, rules, identity);
    const { legal } = result;
    for (let i = legal.length - 1; i > 0; i--) {
      const j = Math.floor(random() * (i + 1));
      [legal[i], legal[j]] = [legal[j], legal[i]];
    }
    return { ...result, seed };
  }

  /** For a space too large to list. `draw(random)` must take every choice from `random`. */
  function sample(draw, { count, rules, seed, identity = JSON.stringify, maxDraws = 10000 }) {
    const random = seededGenerator(seed);
    function* draws() {
      for (let i = 0; i < maxDraws; i++) yield draw(random);
    }
    return { ...filter(draws(), rules, identity, count), seed };
  }

  function filter(candidates, rules, identity, count = Infinity) {
    const counts = rules.map(() => 0);
    const seen = new Set();
    const legal = [];
    let examined = 0;
    let duplicates = 0;
    for (const candidate of candidates) {
      examined += 1;
      const failed = rules.findIndex((rule) => rule.rejects(candidate));
      if (failed >= 0) {
        counts[failed] += 1;
        continue;
      }
      const key = identity(candidate);
      if (seen.has(key)) {
        duplicates += 1;
        continue;
      }
      seen.add(key);
      legal.push(candidate);
      if (legal.length >= count) break;
    }
    const rejections = rules.map((rule, i) => ({ reason: rule.reason, count: counts[i] }));
    return { legal, rejections, duplicates, examined };
  }

  /**
   * Every legal variant in one grid, drawn at `canvas` size by the function the prototype uses
   * and scaled down. `frame(variant)` returns an element. The frames are inert; one button per
   * cell picks it (stretch it over the cell in CSS). The label stays outside the frame. Frames have
   * the canvas's corner, and a `.sheet-ring` that CSS shows on the current or focused cell.
   */
  function contactSheet(container, { space, canvas, scale = 0.3, label, frame, onPick }) {
    const [w, h, radius] = [canvas.width * scale, canvas.height * scale, (canvas.radius ?? 0) * scale];
    const cells = space.legal.map((variant, index) => {
      const number = index + 1;
      const cell = element("div", { className: "sheet-cell" });
      const thumb = element("div", { style: `position:relative;overflow:hidden;width:${w}px;height:${h}px` });
      setCorners(thumb, w, h, radius);
      const view = element("div", { style: `position:absolute;left:0;top:0;width:${canvas.width}px;height:${canvas.height}px;transform:scale(${scale});transform-origin:0 0` });
      view.inert = true;
      view.setAttribute("aria-hidden", "true");
      view.append(frame(variant));
      thumb.append(view);
      const button = element("button", { type: "button", textContent: label(variant, number) });
      button.addEventListener("click", () => onPick(variant, number));
      cell.append(thumb, ring(w, h, radius), button);
      return cell;
    });
    container.classList.add("sheet");
    container.replaceChildren(...cells);
    return cells;
  }

  /** A 2 pt line, 3 pt outside a shape of this size. A clipped element cannot carry it itself. */
  function ring(width, height, radius) {
    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    const outline = document.createElementNS("http://www.w3.org/2000/svg", "path");
    svg.setAttribute("class", "sheet-ring");
    svg.setAttribute("aria-hidden", "true");
    svg.setAttribute("style", `position:absolute;left:0;top:0;width:${width}px;height:${height}px;overflow:visible;pointer-events:none`);
    outline.setAttribute("d", continuousPath(width, height, radius, { inset: -5 }) + continuousPath(width, height, radius, { inset: -3 }));
    outline.setAttribute("fill", "currentColor");
    outline.setAttribute("fill-rule", "evenodd");
    svg.append(outline);
    return svg;
  }

  // MARK: Dials

  /**
   * `groups` is [{ title, dials: [{ name, label, value, min, max, step, unit } | { name, label, value: true }] }].
   * Names match the constraint sheet ("spring.light.duration"). `values` is live. `text()` is
   * what the Copy button should copy: the changed values, ready for the sheet.
   */
  function createDials(container, groups, onChange = () => {}) {
    const all = groups.flatMap((group) => group.dials);
    const initial = Object.fromEntries(all.map((dial) => [dial.name, dial.value]));
    const values = { ...initial };
    const rows = new Map();

    const show = (dial) => {
      const { input, output } = rows.get(dial.name);
      const value = values[dial.name];
      if (typeof dial.value === "boolean") input.checked = value;
      else {
        input.value = value;
        output.textContent = `${format(value, dial.step)}${dial.unit ?? ""}`;
      }
    };
    const set = (name, value) => {
      values[name] = value;
      show(all.find((dial) => dial.name === name));
      onChange(name, value);
    };

    container.replaceChildren(...groups.map((group) => {
      const box = element("fieldset", { className: "dials" });
      box.append(element("legend", { textContent: group.title }));
      for (const dial of group.dials) {
        const id = `dial-${dial.name.replaceAll(".", "-")}`;
        const row = element("label", { className: "dial", htmlFor: id });
        const toggle = typeof dial.value === "boolean";
        const input = element("input", toggle ? { type: "checkbox", id } : { type: "range", id, min: dial.min, max: dial.max, step: dial.step });
        const output = element("output", {});
        input.addEventListener("input", () => set(dial.name, toggle ? input.checked : Number(input.value)));
        row.append(element("span", { textContent: dial.label ?? dial.name }), output, input);
        box.append(row);
        rows.set(dial.name, { input, output });
      }
      return box;
    }));
    all.forEach(show);

    return {
      values,
      set,
      reset: () => all.forEach((dial) => set(dial.name, initial[dial.name])),
      text: () => all
        .filter((dial) => typeof dial.value !== "boolean")
        .map((dial) => `${dial.name}: ${format(values[dial.name], dial.step)}${values[dial.name] === initial[dial.name] ? "" : ` (was ${format(initial[dial.name], dial.step)})`}`)
        .join("\n"),
    };
  }

  /** Named springs as Swift, for the way back: { light: { duration, bounce } }. */
  function swiftSprings(springs) {
    const lines = Object.entries(springs).map(([name, s]) => `  static let ${name} = Spring(duration: ${format(s.duration, 0.01)}, bounce: ${format(s.bounce, 0.01)})`);
    return `enum Motion {\n${lines.join("\n")}\n}`;
  }

  /** Interactive elements smaller than the touch minimum, in the prototype's points. */
  function smallTargets(rootElement, { minimum = 44, scale = 1, selector = "button, a, input, [role=slider], [role=switch]" } = {}) {
    return [...rootElement.querySelectorAll(selector)]
      .map((target) => ({ target, box: target.getBoundingClientRect() }))
      .map(({ target, box }) => ({ target, width: box.width / scale, height: box.height / scale }))
      .filter(({ width, height }) => width > 0 && (width < minimum - 0.5 || height < minimum - 0.5));
  }

  // MARK: Text sizes

  /**
   * [size, leading] in points per iOS text style, from the HIG typography page (its change note
   * is dated 2025-12-16). Use them as CSS variables on the canvas. This imitates Dynamic Type in
   * a fixed frame; it does not follow the reader's own setting.
   */
  const textStyles = {
    large: { largeTitle: [34, 41], title: [28, 34], title2: [22, 28], title3: [20, 25], headline: [17, 22], body: [17, 22], callout: [16, 21], subheadline: [15, 20], footnote: [13, 18], caption: [12, 16], caption2: [11, 13] },
    xxxLarge: { largeTitle: [40, 48], title: [34, 41], title2: [28, 34], title3: [26, 32], headline: [23, 29], body: [23, 29], callout: [22, 28], subheadline: [21, 28], footnote: [19, 24], caption: [18, 23], caption2: [17, 22] },
    AX1: { largeTitle: [44, 52], title: [38, 46], title2: [34, 41], title3: [31, 38], headline: [28, 34], body: [28, 34], callout: [26, 32], subheadline: [25, 31], footnote: [23, 29], caption: [22, 28], caption2: [20, 25] },
    AX5: { largeTitle: [60, 70], title: [58, 68], title2: [56, 66], title3: [55, 65], headline: [53, 62], body: [53, 62], callout: [51, 60], subheadline: [49, 58], footnote: [44, 52], caption: [43, 51], caption2: [40, 48] },
  };

  /** Sets --headline: 17px/22px and so on, for `font: 600 var(--headline) var(--font)`. */
  function applyTextSize(rootElement, size = "large") {
    for (const [name, [points, leading]] of Object.entries(textStyles[size])) {
      rootElement.style.setProperty(`--${name}`, `${points}px/${leading}px`);
    }
  }

  function element(tag, properties) {
    const { style, ...rest } = properties;
    const node = Object.assign(document.createElement(tag), rest);
    if (style) node.setAttribute("style", style);
    return node;
  }

  function mapValues(object, transform) {
    return Object.fromEntries(Object.entries(object).map(([key, value]) => [key, transform(value)]));
  }

  function format(value, step = 0.01) {
    const digits = (String(step).split(".")[1] ?? "").length;
    return Number(value).toFixed(digits);
  }

  return {
    SpringGroup, VelocityTracker, project, rubberBand, createLoop, track,
    continuousCorner, continuousPath, cornerSupport, setCorners, continuousCorners, plainCorners,
    seededGenerator, enumerate, sample, contactSheet,
    createDials, swiftSprings, smallTargets, textStyles, applyTextSize,
  };
});
