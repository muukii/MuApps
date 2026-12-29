// The top layer: what things mean. A meaning is turned into the properties of a component, and a colour's
// meaning into one of the colours in tokens.js. Whoever builds a screen says what a thing is; how that looks is
// decided here, once. Change a line here and everything with that meaning changes.
(function (root, factory) {
  const made = factory();
  if (typeof module === "object" && module.exports) module.exports = made;
  else {
    root.Semantics = made;
    const style = document.createElement("style");
    style.textContent = made.css();
    document.head.prepend(style);
  }
})(typeof self === "undefined" ? this : self, function () {
  "use strict";

  // MARK: Actions

  // What a button does for the person: `set` is what it becomes on ActionButton. `ios` and `android` are the
  // system's own way to say the same.
  const actions = {
    primary: { use: "What this screen is for. At most one on a screen", set: { kind: "filled" }, ios: ".borderedProminent", android: "Button" },
    secondary: { use: "Another way on, next to it or on its own", set: { kind: "soft" }, ios: ".bordered", android: "FilledTonalButton" },
    quiet: { use: "There when it is looked for, silent otherwise", set: { kind: "plain" }, ios: ".borderless", android: "TextButton" },
    confirm: { use: "Says yes to a question. Return does it too", set: { kind: "filled", key: "return" }, ios: ".keyboardShortcut(.defaultAction)", android: "confirmButton of a dialog" },
    cancel: { use: "Leaves everything as it was. Escape does it too", set: { kind: "soft", key: "esc" }, ios: "role: .cancel", android: "dismissButton of a dialog" },
    destructive: { use: "Removes something that does not come back. The label says what. In a dialog Return does not press it", set: { kind: "filled" }, ios: "role: .destructive", android: "Button, with the words that say it" },
  };

  // Where it stands. The place decides size and shape, and has the last word.
  const places = {
    page: { use: "On its own, with room around it", set: { size: "large", shape: "capsule" }, ios: ".controlSize(.large)" },
    row: { use: "In a row with other things: a bar, a list of settings", set: { size: "regular", shape: "capsule" }, ios: ".controlSize(.regular)" },
    box: { use: "Among other things in a box with corners of its own: a dialog, a form", set: { size: "regular", shape: "rounded" }, ios: ".buttonBorderShape(.roundedRectangle)" },
    over: { use: "Above content that moves under it", set: { kind: "floating", size: "compact", shape: "capsule" }, ios: ".glassProminent" },
  };

  // MARK: Choices

  // `part` is the component that shows it. The place decides its size.
  const choices = {
    view: { use: "Changes what the screen shows", part: "SegmentedControl", set: {}, ios: "Picker, .segmented" },
    setting: { use: "Changes how it is shown. Can stand in a row with others", part: "SegmentedControl", set: {}, ios: "Picker, .segmented" },
    filter: { use: "Narrows down what is listed, to one kind at a time", part: "FilterChips", set: {}, ios: "Toggle, .button" },
  };

  // MARK: Colours

  // The meaning of a colour: [value in tokens.js, what it says, colour role in Material 3]. In a style sheet
  // `var(--color-text)`. Component styles use these names only, never the value behind them.
  const colors = {
    text: ["ink", "Read this. Words and icons", "onSurface"],
    "text-secondary": ["soft", "Explains, labels, waits to be filled in", "onSurfaceVariant"],
    "text-receding": ["recede", "Stands back around a highlight, in large text only", "onSurfaceVariant"],
    background: ["ground", "What everything lies on", "surface"],
    container: ["surface", "Holds things that belong together", "surfaceContainer"],
    "container-inner": ["fill", "A container inside a container", "surfaceContainerHigh"],
    control: ["fill", "Can be pressed, chosen or typed in", "surfaceVariant"],
    selection: ["lift", "The one chosen among its neighbours. Quiet: words and icons on it keep their colour", "surfaceBright"],
    separator: ["line", "Two things, not one", "outlineVariant"],
    comparison: ["line", "What an emphasised figure is measured against", "outlineVariant"],
    focus: ["ink", "The keyboard is here", "Set by the system"],
    emphasis: ["tint-color", "This is the one: the main action, a filter that is on, the figure that counts", "primary"],
    "on-emphasis": ["on-tint-color", "Words and icons on emphasis", "onPrimary"],
    "emphasis-soft": ["tint-fill", "Emphasis that can stand beside others: another action, the place you are in", "secondaryContainer"],
    "emphasis-text": ["tint-ink", "Emphasised words, on their own or on emphasis-soft", "onSecondaryContainer"],
    "emphasis-text-over": ["tint-ink-over", "Emphasised words with no face, under a pointer", "None"],
    disabled: ["fill", "Not now", "Set by the system"],
    "on-disabled": ["soft", "Words and icons on what is disabled", "Set by the system"],
    over: ["float", "Lies above content that moves", "primary of the floating button"],
    "on-over": ["on-float", "Words and icons on what floats", "Its content colour"],
    "over-rim": ["rim", "The light on its edge", "None"],
    "over-line": ["edge", "Where it ends and the content begins", "None"],
  };

  // MARK: From meaning to look

  const look = (group, sets, name) => {
    if (!(name in sets)) throw new TypeError(`No ${group} is called "${name}". There are ${Object.keys(sets).join(", ")}`);
    return sets[name].set;
  };
  /** The properties of an ActionButton with this meaning, in this place. Spread them first, then add the label. */
  const button = (meaning = "primary", place = "page") => ({ ...look("action", actions, meaning), ...look("place", places, place) });
  /** The same for a SegmentedControl, or for FilterChips. */
  const choice = (meaning = "view", place = "page") => ({ ...look("choice", choices, meaning), size: look("place", places, place).size });

  function css() {
    const line = ([name, [value]]) => `--color-${name}: var(--${value});`;
    // On every element, because the tint can be set on any of them and its colours follow it.
    return `* {\n  ${Object.entries(colors).map(line).join("\n  ")}\n}\n`;
  }

  /** The same layer for an app: Sources/MuUI/Generated/Semantics.swift in muukii/mu-ui. ActionButton.swift uses it. */
  function swift() {
    const camel = (name) => name.replace(/-(.)/g, (_, c) => c.toUpperCase());
    const each = (sets, make) => Object.entries(sets).map(([name, item]) => make(name, item)).join("\n");
    const shapes = { capsule: ".capsule", rounded: ".roundedRectangle" }, sizes = { compact: ".small", regular: ".regular", large: ".large" };
    const tint = { "tint-color": "color", "on-tint-color": "on", "tint-fill": "fill", "tint-ink": "ink", float: "float", rim: "rim", edge: "edge" };
    const neutral = Object.entries(colors).filter(([, [value]]) => !(value in tint) && value !== "tint-ink-over"); // that one is for a pointer on the web
    return `import SwiftUI

// Made from the page MuDesignSystem (semantics.js). Do not edit here: change the meaning on the page.

/// What an action does for the person. How that looks is decided here and nowhere else.
public enum ActionMeaning: Sendable {
${each(actions, (name, { use }) => `  /// ${use}.\n  case ${name}`)}

  public var kind: ActionButtonKind {
    switch self {
    case ${Object.keys(actions).filter((name) => actions[name].set.kind === "filled").map((name) => `.${name}`).join(", ")}: .filled
    case ${Object.keys(actions).filter((name) => actions[name].set.kind === "soft").map((name) => `.${name}`).join(", ")}: .soft
    case ${Object.keys(actions).filter((name) => actions[name].set.kind === "plain").map((name) => `.${name}`).join(", ")}: .plain
    }
  }

  /// VoiceOver, menus and alerts use the role too.
  public var role: ButtonRole? {
    switch self {
    case .cancel: .cancel
    case .destructive: .destructive
    default: nil
    }
  }
}

/// Where a control stands: its size and its shape.
public enum ControlPlace: Sendable {
${each(places, (name, { use }) => `  /// ${use}.\n  case ${name}`)}

  public var size: ControlSize {
    switch self {
${each(places, (name, { set }) => `    case .${name}: ${sizes[set.size]}`)}
    }
  }

  public var shape: ButtonBorderShape {
    switch self {
${each(places, (name, { set }) => `    case .${name}: ${shapes[set.shape]}`)}
    }
  }
}

extension DS {
  /// Colours by what they say. The ones that follow the tint are in \`DS.Tint\`, by the same meanings:
${Object.entries(colors).filter(([, [value]]) => value in tint).map(([name, [value]]) => `  /// ${camel(name)} is \`${value === "tint-color" ? "\\.tintColor" : tint[value]}\`.`).join("\n")}
  public enum Meaning {
${neutral.map(([name, [value, use]]) => `    /// ${use}.\n    public static let ${camel(name)} = Colors.${camel(value)}`).join("\n")}
  }
}
`;
  }

  return { actions, places, choices, colors, button, choice, css, swift };
});
