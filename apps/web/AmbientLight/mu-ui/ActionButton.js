// The system's button. Needs tokens.js and DesignPlayground.js (continuous corners).
// Three kinds, by how much they ask for attention, one that floats above content, and the three
// heights of the system. All of its
// colour comes from --tint-color. The page's own buttons are made here too.
// Behaviour: <ui-button> of UI SDK (vendor/ui-sdk.js) around a native button, or its <ui-toggle> for one that
// stays on. The looks are ours.
(function (root, factory) {
  const node = typeof module === "object";
  const make = factory(node ? require("../../DesignPlayground.js") : root.DesignPlayground, node ? require("../../tokens.js") : root.Tokens);
  if (typeof module === "object" && module.exports) module.exports = make;
  else root.ActionButton = make;
})(typeof self === "undefined" ? this : self, function (kit, Tokens) {
  "use strict";

  const kinds = ["filled", "soft", "plain", "floating"];
  const sizes = ["compact", "regular", "large"];
  const shapes = ["capsule", "rounded"];
  const KEYS = { esc: "esc", return: "M15.5 5V9.5A2.5 2.5 0 0 1 13 12H4.5M7.8 8.7L4.5 12L7.8 15.3" };

  const properties = (() => {
    const { define, choice, flag, number, text, event, other } = typeof Properties === "undefined" ? require("../../properties.js") : Properties;
    return define("ActionButton", {
      kind: choice(kinds, "filled", "How much it asks for attention"),
      size: choice(sizes, "large", "Height, padding and label"),
      shape: choice(shapes, "capsule", "The corners"),
      iconOnly: flag("The label is only spoken, and the button as wide as it is high", "look"),
      key: choice(Object.keys(KEYS), null, "Shows the key that does the same. A dialog listens for it; anywhere else the screen has to", "look"),
      chosen: other("true, false, or null for one that does not stay on", null, "Whether it is on now. On or off then decides the face, in place of kind", "state"),
      disabled: flag("Cannot be pressed"),
      label: text("The words, or what is spoken for an icon alone"),
      icon: other("A path on a 20 \u00d7 20 grid", null, "A drawing before the label"),
      count: number("How many there are, after the label"),
      href: text("Makes it a link to there", null),
      onPress: event("Runs when it is pressed. While its promise is open, no other press counts"),
    }, { speed: () => 1, still: null });
  })();

  /**
   * `kind` is one of `kinds`, `size` one of `sizes`, `shape` one of `shapes`. `icon` is a path on a 20 x 20 grid, before the
   * label; with `iconOnly` the label is only spoken. `key`, "esc" or "return", shows the key that does the same. `onPress` may return a promise: until it settles the
   * button is pending and takes no other press. `href` makes it a link. With `chosen` true or false it stays on or
   * off: a press only asks through `onPress`, and the button changes when `setChosen` is called. `still` ("rest" or
   * "pressed") draws one state with no interaction. Call `kit.continuousCorners` once it is on the page.
   */
  function create(given) {
    const { label, kind, size, shape, icon, iconOnly, key, chosen, count, href, disabled, onPress, speed, still } = properties.read(given);
    const element = document.createElement(still ? "span" : href === null ? "button" : "a");
    const face = document.createElement("span");
    if (icon) {
      face.innerHTML = '<svg viewBox="0 0 20 20" aria-hidden="true"><path/></svg>';
      face.querySelector("path").setAttribute("d", icon);
    }
    const stays = chosen !== null && href === null;
    const inner = kind === "floating" && !stays && document.createElement("i"); // the lit rim is what shows around this
    if (inner) face.append(inner);
    const text = document.createElement("span");
    if (!iconOnly) face.append(text);
    if (count !== null) {
      const number = document.createElement("small");
      number.textContent = String(count);
      face.append(number);
    }
    if (key) {
      const hint = document.createElement("kbd");
      hint.setAttribute("aria-hidden", "true");
      if (key === "esc") { hint.className = "cap"; hint.dataset.corner = String(Tokens.corner.mark[0]); hint.textContent = KEYS.esc; }
      else hint.innerHTML = `<svg viewBox="0 0 20 20"><path d="${KEYS[key]}"/></svg>`;
      face.append(hint);
    }
    element.append(face);

    const setLabel = (next) => { if (iconOnly) element.setAttribute("aria-label", next); else text.textContent = next; };
    let now = { size, shape, chosen };
    const fitCorner = () => {
      const radius = now.shape === "rounded" ? Tokens.rounded[now.size] : Infinity;
      const corner = (gap) => (radius === Infinity ? "capsule" : String(Tokens.concentric(radius, gap)));
      face.dataset.corner = corner(0);
      if (inner) inner.dataset.corner = corner(1);
    };
    /** Call `kit.continuousCorners` after either of the two. */
    const setShape = (next) => { now.shape = next; fitCorner(); };
    // The wrapper takes no room of its own; what is seen and styled is the button inside it.
    const host = still || href !== null ? element : document.createElement(stays ? "ui-toggle" : "ui-button");
    if (host !== element) host.append(element);
    const draw = () => {
      const look = !stays ? kind : now.chosen ? "soft" : "unchosen";
      element.className = `action ${look} ${now.size}${stays ? " stays" : ""}${icon ? " with-icon" : ""}${iconOnly ? " icon-only" : ""}${still === "pressed" ? " pressed" : ""}`;
      if (stays && !still) host.pressed = now.chosen;
    };
    const setSize = (next) => { now.size = next; fitCorner(); draw(); };
    const setChosen = (next) => { now.chosen = next; draw(); };
    const linked = !still && href !== null;
    let off = disabled;
    const setDisabled = (next) => {
      off = next;
      host.toggleAttribute(still ? "data-disabled" : "disabled", next);
      if (!linked) return;
      // The browser knows no link that is off: without its address it leads nowhere, and it still says what it is.
      if (next) { element.removeAttribute("href"); element.setAttribute("role", "link"); element.setAttribute("aria-disabled", "true"); }
      else { element.href = href; element.removeAttribute("role"); element.removeAttribute("aria-disabled"); }
    };
    setLabel(label);
    setSize(size);
    setDisabled(disabled);
    if (still) element.setAttribute("aria-hidden", "true");
    else {
      if (!linked) element.type = "button";
      if (linked) element.addEventListener("click", (event) => { if (!off) onPress(event); });
      else if (stays) host.addEventListener("pressedchange", (event) => { onPress(event); if (now.chosen !== event.detail.value) event.preventDefault(); });
      else host.addEventListener("action", (event) => { const work = onPress(event); if (typeof work?.then === "function") event.detail.waitUntil(work); });
      element.addEventListener("pointerdown", () => element.style.setProperty("--press-time", `${0.2 / speed()}s`));
    }
    return { element: host, button: element, setLabel, setSize, setShape, setChosen, setDisabled };
  }

  return { create, kinds, sizes, shapes, properties };
});
