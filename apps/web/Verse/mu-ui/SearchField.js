// The system's search field. Needs tokens.js and DesignPlayground.js (continuous corners).
// The field in this page's bar is made here too.
// Behaviour: <ui-input-group>, <ui-input> and <ui-input-clear> of UI SDK around a native input. The looks are ours.
(function (root, factory) {
  const make = factory();
  if (typeof module === "object" && module.exports) module.exports = make;
  else root.SearchField = make;
})(typeof self === "undefined" ? this : self, function () {
  "use strict";

  const sizes = ["regular", "large"];

  const properties = (() => {
    const { define, choice, flag, text, event } = typeof Properties === "undefined" ? require("../../properties.js") : Properties;
    return define("SearchField", {
      size: choice(sizes, "large", "Height and side padding"),
      disabled: flag("Cannot be typed in"),
      value: text("The text in it", ""),
      placeholder: text("The word in the empty field", "Search"),
      label: text("Spoken for the field", "Search"),
      id: text("Its id in the page", null),
      onInput: event("Gets the text at every change"),
    }, { still: null });
  })();

  /**
   * `label` is only spoken. `onInput` gets the text at every change. `still` ("rest" or "focused")
   * draws one state with no interaction. It is as wide as its container.
   * Call `kit.continuousCorners` once it is on the page.
   */
  function create(given) {
    const { label, placeholder, value, id, size, disabled, onInput, still } = properties.read(given);
    const element = document.createElement(still ? "span" : "ui-input-group");
    element.dataset.corner = "capsule";
    element.innerHTML = '<svg viewBox="0 0 20 20" aria-hidden="true"><circle cx="9" cy="9" r="5.2"/><path d="M13 13L16.5 16.5"/></svg>';
    const input = document.createElement(still ? "span" : "input");
    const part = (tag, child) => { const node = document.createElement(tag); node.append(child); return node; };
    const clear = document.createElement("button");
    const field = still ? input : part("ui-input", input);
    element.append(field);
    let now = { size, disabled };
    const draw = () => { element.className = `sfield ${now.size}${now.disabled ? " off" : ""}${still === "focused" ? " focused" : ""}`; };
    const setSize = (next) => { now.size = next; draw(); };
    const setDisabled = (next) => { now.disabled = next; if (!still) input.disabled = next; draw(); }; // the wrapper reads it from the field
    /** Changes the text without telling `onInput`. */
    const setValue = (next) => { if (field.isConnected) field.value = next; else input.value = next; };
    if (still) {
      element.setAttribute("aria-hidden", "true");
      input.className = value ? "typed" : "typed empty";
      input.textContent = value || placeholder;
    } else {
      input.type = "search";
      input.autocomplete = "off";
      input.spellcheck = false;
      input.placeholder = placeholder;
      input.value = value;
      if (id) input.id = id;
      input.setAttribute("aria-label", label);
      input.addEventListener("input", () => onInput(input.value));
      clear.type = "button";
      clear.className = "wipe";
      clear.setAttribute("aria-label", "Clear");
      clear.innerHTML = '<svg viewBox="0 0 20 20" aria-hidden="true"><path d="M6 6L14 14M14 6L6 14"/></svg>';
      element.append(part("ui-input-clear", clear)); // shown while there is text; Escape clears too
    }
    setDisabled(disabled);
    return { element, input, setValue, setSize, setDisabled };
  }

  return { create, sizes, properties };
});
