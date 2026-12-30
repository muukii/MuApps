// One choice out of a few, side by side. Needs tokens.js and DesignPlayground.js.
// The marker is a quiet highlight behind the labels, so no label changes colour. A line stands between two
// choices and fades while the marker is next to it. Press a choice, drag the marker, or use the arrow keys.
// Behaviour: <ui-segmented-control> of UI SDK holds the value, the focus and the keys. The marker is ours,
// in place of its indicator, because it is dragged and the lines answer to it.
(function (root, factory) {
  const node = typeof module === "object";
  const make = factory(node ? require("../../DesignPlayground.js") : root.DesignPlayground, node ? require("../../tokens.js") : root.Tokens);
  if (typeof module === "object" && module.exports) module.exports = make;
  else root.SegmentedControl = make;
})(typeof self === "undefined" ? this : self, function (kit, Tokens) {
  "use strict";

  const CLEAR = 12; // points between the marker and a line that is fully there
  const { motion } = Tokens;
  const px = (value) => `${Math.round(value * 1000) / 1000}px`;

  /** The marker at `index`, which may lie between two choices. `cells` is [{ x, width }, ...]. */
  function markerAt(cells, index) {
    const at = Math.min(cells.length - 1, Math.max(0, index)), i = Math.floor(at), share = at - i;
    const a = cells[i], b = cells[Math.min(i + 1, cells.length - 1)];
    return { x: a.x + (b.x - a.x) * share, width: a.width + (b.width - a.width) * share };
  }

  /** The index, between choices too, whose marker has its centre at `x`. Stops at both ends. */
  function indexAt(cells, x) {
    const middle = cells.map((cell) => cell.x + cell.width / 2);
    if (x <= middle[0]) return 0;
    for (let i = 1; i < middle.length; i++) if (x <= middle[i]) return i - 1 + (x - middle[i - 1]) / (middle[i] - middle[i - 1]);
    return middle.length - 1;
  }

  /** How much of the line at `x` shows, 0 to 1: nothing under the marker or right beside it. */
  function lineAt(marker, x) {
    return Math.min(1, Math.max(0, marker.x - x, x - marker.x - marker.width) / CLEAR);
  }

  const properties = (() => {
    const { define, choice, flag, text, list, event, other } = typeof Properties === "undefined" ? require("../../properties.js") : Properties;
    return define("SegmentedControl", {
      size: choice(["compact", "regular", "large"], "large", "Height and label"),
      equal: flag("Every choice as wide as the others", "look"),
      disabled: flag("Cannot be pressed"),
      value: { ...other("One of the choices", undefined, "The choice that is made", "state"), startsAs: "The first" },
      options: list("The choices, each a label and a value", "[[label, value], ...]"),
      label: text("Spoken for the whole control", ""),
      onChange: event("Gets the value of a new choice"),
    }, { speed: () => 1, still: null });
  })();

  /**
   * `options` is [[label, value], ...]. `label` is spoken for the whole control. `equal` gives every
   * choice the same width. `still` is an index, 0.5 for halfway, drawn with no interaction.
   */
  function create(given) {
    const { label, options, value = given.options[0][1], size, equal, disabled, onChange, speed, still } = properties.read(given);
    const element = document.createElement(still === null ? "ui-segmented-control" : "div");
    const make = (tag, className, parent) => { const node = document.createElement(tag); node.className = className; parent.append(node); return node; };
    make("i", "seg-track", element).dataset.corner = "capsule";
    const marker = make("span", "seg-marker", element); // before the choices, so that it lies behind them
    marker.setAttribute("aria-hidden", "true");
    const lines = options.slice(1).map(() => make("i", "seg-line", element));
    const cells = options.map(([text], i) => {
      const cell = make(still === null ? "ui-segmented-control-item" : "span", "seg-cell", element);
      if (still === null) cell.setAttribute("value", String(i));
      cell.textContent = text;
      return cell;
    });

    let index = Math.max(0, options.findIndex(([, own]) => own === value));
    let off = disabled;
    let places = null; // [{ x, width }], read from the page: labels decide the widths
    const spot = new kit.SpringGroup({ x: 0, width: 0 }, motion.close);
    const press = new kit.SpringGroup({ amount: 0 }, motion.press);
    const reduced = () => Boolean(globalThis.matchMedia?.("(prefers-reduced-motion: reduce)").matches);

    function draw() {
      if (!places) return;
      const { x, width } = spot.value;
      marker.style.width = px(width);
      marker.style.transform = `translateX(${px(x)}) scale(${(1 - 0.04 * press.value.amount).toFixed(4)})`;
      lines.forEach((line, i) => line.style.setProperty("--shown", lineAt(spot.value, places[i + 1].x).toFixed(3)));
      kit.setCorners(marker, width, marker.offsetHeight, Infinity);
    }
    const loop = kit.createLoop((dt) => {
      spot.step(dt);
      press.step(dt);
      const done = (spot.held || spot.settled()) && press.settled(0.005);
      if (done && !spot.held) spot.jump(spot.target);
      draw();
      return !done;
    }, { speed });

    /** Tells the control without it answering: a value that is set makes no event. */
    const mark = () => { if (still === null) element.value = String(index); };
    /** Moves the marker to the choice, from wherever it is and as fast as it is going. */
    function travel() {
      if (!places) return;
      const target = markerAt(places, index);
      if (reduced()) { spot.jump(target); draw(); return; }
      const { push, use, ...spring } = motion.close;
      spot.to(target, spring, { x: spot.velocity.x + push * (target.x - spot.value.x), width: spot.velocity.width + push * (target.width - spot.value.width) });
      loop.start();
    }
    function choose(next, { tell = true } = {}) {
      const changed = next !== index;
      index = next;
      if (!tell) mark();
      travel();
      if (changed && tell) onChange(options[index][1]);
    }
    function pressed(amount) {
      if (reduced()) return;
      press.to({ amount });
      loop.start();
    }

    if (still === null) {
      if (label) element.setAttribute("aria-label", label);
      let drag = null, dragged = false;
      element.addEventListener("valuechange", (event) => {
        // The click that ends a drag is not a press.
        if (dragged && event.detail.reason === "item-press") event.preventDefault();
        else choose(Number(event.detail.value));
      });
      element.addEventListener("pointerdown", (event) => {
        dragged = false;
        if (event.button > 0 || !places || off) return;
        // On a card everything is enlarged, so the finger's way is measured in the control's own points.
        const box = element.getBoundingClientRect(), scale = box.width / element.offsetWidth || 1;
        const x = (event.clientX - box.left) / scale;
        if (x < spot.value.x || x > spot.value.x + spot.value.width) return; // only the marker can be dragged
        drag = { id: event.pointerId, from: event.clientX, scale, middle: spot.value.x + spot.value.width / 2 };
        element.setPointerCapture?.(drag.id); // the finger may leave the row
        pressed(1);
      });
      element.addEventListener("pointermove", (event) => {
        if (!drag || event.pointerId !== drag.id) return;
        const way = (event.clientX - drag.from) / drag.scale;
        if (!dragged) {
          if (Math.abs(way) < 4) return;
          dragged = true;
        }
        spot.hold(markerAt(places, indexAt(places, drag.middle + way)));
        loop.start();
      });
      const lift = (event) => {
        if (!drag || event.pointerId !== drag.id) return;
        drag = null;
        pressed(0);
        if (!dragged) return;
        const next = event.type === "pointerup" ? Math.round(indexAt(places, spot.value.x + spot.value.width / 2)) : index;
        if (next === index || !element.api.setValue(String(next))) travel(); // back to where it was
        setTimeout(() => { dragged = false; }); // after the click that ends the drag
      };
      element.addEventListener("pointerup", lift);
      element.addEventListener("pointercancel", lift);
    } else element.setAttribute("aria-hidden", "true");

    /** Widths follow the labels, the font and the room there is, so they are read, not assumed. */
    function measure() {
      if (!element.offsetWidth) return;
      places = cells.map((cell) => ({ x: cell.offsetLeft, width: cell.offsetWidth }));
      lines.forEach((line, i) => { line.style.left = px(places[i + 1].x); });
      if (!spot.held) spot.jump(markerAt(places, still ?? index));
      draw();
    }
    const setSize = (next) => { element.className = `segmented ${next}${equal ? " equal" : ""}`; measure(); };
    const setDisabled = (next) => { off = next; element.toggleAttribute(still === null ? "disabled" : "data-disabled", next); };
    setSize(size);
    setDisabled(disabled);
    mark();
    if (typeof ResizeObserver !== "undefined") {
      const sizes = new ResizeObserver(measure);
      for (const cell of cells) sizes.observe(cell);
    }
    return { element, measure, setSize, setDisabled, select: (next) => choose(options.findIndex(([, own]) => own === next), { tell: false }), get value() { return options[index][1]; }, get marker() { return { ...spot.value }; } };
  }

  return { create, markerAt, indexAt, lineAt, properties };
});
