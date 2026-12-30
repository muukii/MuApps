// The design system's values, in one place. The page, every component on it, the foundations view
// and the Swift file all read them from here. Change a value here and nowhere else.
(function (root, factory) {
  const tokens = factory();
  if (typeof module === "object" && module.exports) module.exports = tokens;
  else {
    root.Tokens = tokens;
    const style = document.createElement("style");
    style.textContent = tokens.css();
    document.head.prepend(style);
  }
})(typeof self === "undefined" ? this : self, function () {
  "use strict";

  // The one colour that marks what matters: [light, dark]. Black and white until one is picked.
  // Everything emphasised follows it, on the page (--tint-color) and in an app (.tintColor(_:)).
  const tintColor = ["#141413", "#f2f2f0"];

  // The palette: name, light, dark. Nordic: soft and full colours side by side, in the order they stand in.
  // The deep ones get lighter in the dark, the pale ones stay as they are. Any other colour works too.
  const tints = [
    ["Black and white", ...tintColor],
    ["Navy", "#354c65", "#5b7a9a"], ["Blue", "#3b6390", "#4d7fb5"], ["Steel blue", "#5a798e", "#6d8da2"], ["Dusty blue", "#6c8a95", "#9bb7c0"],
    ["Petrol", "#206365", "#338487"], ["Green", "#4c8767", "#82bd9d"], ["Olive", "#6b6e3c", "#80834a"],
    ["Apricot", "#cba36e", "#cba36e"], ["Yellow", "#d1ba74", "#d1ba74"], ["Pale mint", "#c8cdb8", "#c8cdb8"],
    ["Red", "#d9333f", "#e53945"], ["Terracotta", "#a8725b", "#b37e68"], ["Blush", "#cfb5a8", "#cfb5a8"],
    ["Mauve", "#d3a7c2", "#d3a7c2"], ["Lavender", "#c6c5dc", "#d3d2e4"],
  ];

  // name: [light, dark, what it is for]. These do not follow the tint.
  const color = {
    ground: ["#f4f4f3", "#111110", "The page behind everything"],
    surface: ["#ffffff", "#232322", "Cards, code"],
    fill: ["#e8e8e6", "#30302e", "Things to press or choose"],
    lift: ["#ffffff", "#474744", "The chosen one among things on fill"],
    line: ["#e0e0dd", "#353533", "Dividers"],
    ink: ["#141413", "#f2f2f0", "Text, icons, focus rings"],
    soft: ["#666663", "#a3a39f", "Secondary text"],
    recede: ["#868682", "#7c7c78", "Around a highlight, in large text only"],
    "on-float": ["#ffffff", "#ffffff", "Text and icons on what floats"],
  };

  // The same names when someone asks their device for more contrast. Lines and outlines then reach 3 to 1.
  const more = {
    line: ["#767673", "#9a9a96"],
    soft: ["#3f3f3c", "#d2d2ce"],
    recede: ["#666663", "#a3a39f"],
  };

  // Worked out from the tint, so that any tint stays readable. [light, dark] is what a tint without
  // colour gives, and the fallback for a browser that cannot work it out.
  const derived = {
    "on-tint-color": ["#ffffff", "#000000", "Text on tintColor: white or black, whichever is seen better"],
    "tint-fill": ["#d5d5d4", "#383837", "Quiet buttons and quiet selections"],
    "tint-ink": ["#141413", "#f2f2f0", "Text in the tint, moved until it reads"],
    "tint-ink-over": ["#4e4e4d", "#a5a5a3", "The same text under a pointer, a step away. On the web only"],
    float: ["#1c1c1b", "#3d3d3b", "Controls above content"],
    rim: ["#373735", "#5a5a57", "The lit rim of what floats"],
    edge: ["#0c0c0b", "#151514", "The hairline around what floats"],
  };
  // The tint is shown as it was picked; the text on it fits the colour. White as long
  // as it is seen better than black. That is a matter of the eye, not of the usual contrast ratio,
  // which calls for black on a mid blue where white plainly looks right. The two meet at this luminance.
  const FLIP = 0.36;
  // With more contrast asked for, the usual ratio decides: here black and white reach the same, 4.58 to 1.
  const FLIP_MORE = 0.179;
  const FILL = [0.12, 0.2]; // share of the tint in tint-fill, on the ground
  const INK = [0.46, 0.8]; // oklch lightness: at most, on light; at least, on dark
  const INK_MORE = [0.38, 0.92]; // 7 to 1
  // Text without a face changes its lightness under a pointer. A colour goes further away from the ground;
  // beyond these lightnesses, as with black and white, there is nowhere left to go, so it comes nearer.
  const OVER = { ends: [0.25, 0.88], further: [0.2, 0.15], nearer: 0.24 };
  const OVER_MORE = { end: 0.94, nearer: 0.16 }; // with more contrast asked for: still 7 to 1
  // What floats is a deep shade of the tint. The more colour the tint has, the closer the shade comes to
  // these lightnesses, measured from a gold button; its chroma falls with its lightness, so the hue holds.
  const DEEP = { full: 0.12, to: { float: 0.545, rim: 0.605, edge: 0.4 } };
  // Darkened yellow looks olive, so yellows turn towards orange on the way down: at most this many
  // degrees at this hue, less on both sides of it, and none this far away.
  const GOLD = { turn: 22, hue: 100, reach: 25 };

  // MARK: Colour arithmetic. The CSS and the Swift version below do the same sums.

  const linear = (v) => (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4);
  const encoded = (v) => (v <= 0.0031308 ? v * 12.92 : 1.055 * v ** (1 / 2.4) - 0.055);
  const rgb = (hex) => [1, 3, 5].map((i) => linear(parseInt(hex.slice(i, i + 2), 16) / 255));
  const luminance = (hex) => { const [r, g, b] = rgb(hex); return 0.2126 * r + 0.7152 * g + 0.0722 * b; };
  function lab(hex) {
    const [r, g, b] = rgb(hex);
    const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    return [0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s, 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s, 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s];
  }
  function unlab([L, a, b]) {
    const l = (L + 0.3963377774 * a + 0.2158037573 * b) ** 3, m = (L - 0.1055613458 * a - 0.0638541728 * b) ** 3, s = (L - 0.0894841775 * a - 1.291485548 * b) ** 3;
    return "#" + [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s, -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s, -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s]
      .map((v) => Math.round(encoded(Math.min(1, Math.max(0, v))) * 255).toString(16).padStart(2, "0")).join("");
  }
  const lightness = (hex) => +lab(hex)[0].toFixed(3);

  const climb = (name, mode) => +((DEEP.to[name] - lightness(derived[name][mode])) / DEEP.full).toFixed(3);

  /** What a tint gives in one mode (0 light, 1 dark): { name: hex }. `raised` is with more contrast. */
  function derive(tint, mode, raised = false) {
    const inkAt = raised ? INK_MORE : INK;
    const [l, a, b] = lab(tint), c = Math.hypot(a, b);
    const hue = (Math.atan2(b, a) * 180 / Math.PI + 360) % 360;
    const turned = (hue - GOLD.turn * Math.max(0, 1 - Math.abs(hue - GOLD.hue) / GOLD.reach)) * Math.PI / 180;
    const deep = (name) => {
      const to = lightness(derived[name][mode]) + Math.min(c, DEEP.full) * climb(name, mode), kept = Math.min(1, to / Math.max(l, 0.01));
      return unlab([to, c * kept * Math.cos(turned), c * kept * Math.sin(turned)]);
    };
    const ground = lab(color.ground[mode]);
    const ink = mode ? Math.max(l, inkAt[1]) : Math.min(l, inkAt[0]), away = mode ? 1 : -1;
    const end = mode && raised ? OVER_MORE.end : OVER.ends[mode];
    const over = ink * away > end * away ? ink - away * (raised ? OVER_MORE : OVER).nearer : ink + away * OVER.further[mode];
    return {
      "on-tint-color": luminance(tint) < (raised ? FLIP_MORE : FLIP) ? "#ffffff" : "#000000",
      "tint-fill": unlab([l, a, b].map((v, i) => v * FILL[mode] + ground[i] * (1 - FILL[mode]))),
      "tint-ink": unlab([ink, a, b]),
      "tint-ink-over": unlab([over, a, b]),
      float: deep("float"), rim: deep("rim"), edge: deep("edge"),
    };
  }

  function derivedCSS() {
    const T = "var(--tint-color)";
    const white = "clamp(0, (var(--flip) - y) * 9999, 1)"; // 1 or 0, since CSS has no "if" here
    const both = (make) => `light-dark(${make(0)}, ${make(1)})`;
    const deep = (name) => both((mode) => {
      const to = `(${lightness(derived[name][mode])} + min(c, ${DEEP.full}) * ${climb(name, mode)})`;
      return `oklch(from ${T} calc${to} calc(c * min(1, ${to} / max(l, .01))) calc(h - ${GOLD.turn} * max(0, 1 - max(h - ${GOLD.hue}, ${GOLD.hue} - h) / ${GOLD.reach})))`;
    });
    return [
      `--on-tint-color: color(from ${T} xyz-d65 calc(${white} * .9505) ${white} calc(${white} * 1.0891));`,
      `--tint-fill: ${both((mode) => `color-mix(in oklab, ${T} ${FILL[mode] * 100}%, var(--ground))`)};`,
      `--tint-ink: ${both((mode) => `oklch(from ${T} ${mode ? "max" : "min"}(l, var(--ink-${mode ? "dark" : "light"})) c h)`)};`,
      `--tint-ink-over: ${both((mode) => {
        const near = mode ? `clamp(0, (l - var(--over-end)) * 9999, 1)` : `clamp(0, (${OVER.ends[0]} - l) * 9999, 1)`, [to, from] = mode ? ["+", "-"] : ["-", "+"];
        return `oklch(from var(--tint-ink) calc(l + ${near} * (0 ${from} var(--over)) + (1 - ${near}) * (0 ${to} ${OVER.further[mode]})) c h)`;
      })};`,
      ...["float", "rim", "edge"].map((name) => `--${name}: ${deep(name)};`),
    ].join("\n    ");
  }

  const FAMILY = '-apple-system, BlinkMacSystemFont, "SF Pro Text", "Hiragino Sans", "Noto Sans JP", system-ui, sans-serif';
  // name: [weight, size on the web, line height, what it is for, text style on iOS, role in Material 3].
  // Sizes are points at the reader's normal text size and grow with it; [least, most] also follows the
  // window. Apps take the size of their platform's own style, so that it scales the way people expect.
  const type = {
    display: [700, [30, 56], 1.15, "The first heading", "largeTitle", "displaySmall"],
    title: [700, [26, 34], 1.25, "Title of a view", "title", "headlineMedium"],
    heading: [600, 24, 1.3, "Heading of a section", "title2", "titleLarge"],
    strong: [600, 16, 1.5, "Names", "headline", "titleMedium"],
    body: [400, 16, 1.7, "Reading text", "body", "bodyLarge"],
    small: [400, 14, 1.6, "Notes", "subheadline", "bodyMedium"],
    control: [500, 15, 1.3, "Labels in 36 and 44 pt controls", "subheadline", "labelLarge"],
    label: [500, 13, 1.3, "Labels in 28 pt controls", "footnote", "labelMedium"],
  };
  const rem = (points) => `${+(points / 16).toFixed(4)}rem`;
  // Between 360 and 1040 points of window; the rem keeps it growing with the text size as well.
  const fluid = ([least, most]) => { const per = (most - least) / 680; return `clamp(${rem(least)}, ${rem(least - per * 360)} + ${+(per * 100).toFixed(2)}vw, ${rem(most)})`; };
  const sizeCSS = (size) => (Array.isArray(size) ? fluid(size) : rem(size));

  const space = [4, 8, 12, 16, 24, 32, 48, 64];

  // Always continuous. Something inside another shape has the outer corner minus the gap.
  const corner = { mark: [4, "16 pt pictures"], small: [8, "Small surfaces"], medium: [14, "Code, containers"], card: [22, "The 4:3 card"], capsule: [Infinity, "What is pressed, what floats"] };

  // A button whose shape is "rounded" instead of a capsule, by its height: about a third of it.
  const rounded = { compact: 8, regular: 11, large: 14 };

  /**
   * The corner of a shape that sits in another's corner, `gap` points in on both sides: both corners
   * then turn around one centre. Never sharper than `least`. A capsule in a capsule stays one.
   */
  const concentric = (outer, gap, least = corner.mark[0]) => (outer === Infinity ? Infinity : Math.max(outer - gap, least));

  // Pages that present something, such as a landing page: larger words and more room than an app has.
  // Sizes are [least, most] points between 390 and 1120 points of room, not of window.
  const page = {
    type: {
      hero: [600, [42, 64], 1.06, "The first sentence of a page"],
      statement: [600, [31, 46], 1.09, "One thing at a time"],
      aside: [600, [26, 30], 1.2, "Beside figures and questions"],
    },
    tracking: -0.022, // of the size, for all three
    width: 1120,
    gap: [96, 160], // between two parts
    corner: 40, // of a large panel
    frame: { rim: ["#8c8c88", "#6a6a66"], body: ["#0c0c0b", "#000000"] }, // the drawn phone, [light, dark]. It never takes the tint
    bar: { height: 56, width: 700, top: 12, after: 32 }, // floats once the page has moved `after` points
    arrive: { duration: 0.6, bounce: 0, push: 3, way: 24, step: 70 }, // way in points, step in ms from one to the next
  };
  const roomy = ([least, most]) => { const per = (most - least) / 730; return `clamp(${rem(least)}, ${rem(least - per * 390)} + ${+(per * 100).toFixed(2)}cqi, ${rem(most)})`; };

  // The least width of the buttons and segments this system draws itself, in heights: on iOS the system's own
  // width stays. Not a rule for shapes:
  // circles and shorter capsules are both fine.
  const capsuleRatio = 1.8;

  // What this system does not use, also when a pasted UI has it. The foundations show the list, and
  // the checks look for `web` in the page's files and `swift` in the Swift ones.
  const avoid = [
    { what: "Ovals", instead: "A circle or a continuous capsule, short ones included", why: "Reads as a squashed circle and stands out among even corners",
      web: /<ellipse|ellipse\(|border-radius:\s*50%/, swift: /\bEllipse\(/ },
    { what: "Circular-arc corners", instead: "Continuous corners, on capsules too", why: "The edge seems to break where the line meets the arc",
      web: /border-radius/, swift: /\.circular\b|\.cornerRadius\(/ },
    { what: "Nested corners with the same radius", instead: "Inner radius = outer radius \u2212 gap", why: "The gap swells at the corner and the two shapes look unrelated" },
    { what: "On the web, inputs drawn by the browser", instead: "Draw the face here and lay the real input over it, transparent", why: "The same page changes shape from device to device. In an app the system's own part is right",
      web: /type[:=]\s*"(checkbox|radio|range)"/ },
    { what: "A background behind a component", instead: "The component alone on a plain card", why: "It hides the shape and colour of the component itself" },
    { what: "A face around a text button, on hover or press", instead: "The words change their shade", why: "The room kept for it pushes the words out of line",
      web: /\.plain[\w-]*:(hover|active)[^{}]*\{[^}]*(background|box-shadow|border)\s*:(?!\s*none)/ },
    { what: "An underline on hover", instead: "Nothing, or a change of colour or face", why: "The line jumps in under words that are being read",
      web: /:hover[^{}]*\{[^}]*underline/ },
    { what: "A second accent colour", instead: "tintColor and the colours worked out from it", why: "Nothing says which one matters" },
  ];

  // Heights at the normal text size: on the web and iOS, and on Android. All of them grow with the text.
  const height = { compact: [28, "Small controls above content", 32], regular: [36, "Used side by side", 40], large: [44, "Pressed on its own, or by a finger", 48] };
  const icon = { small: 16, regular: 20 }; // they grow with the text too

  // `push` is the speed at the start, in whole travels per second: things answer at once.
  const motion = {
    open: { duration: 0.28, bounce: 0.16, push: 21, use: "Appear, open" },
    close: { duration: 0.36, bounce: 0.08, push: 9, use: "Disappear, return, move" },
    press: { duration: 0.2, bounce: 0, push: 0, use: "Press, release" },
    openDelay: 250, // ms the mouse has to rest on something before it opens
    touchLinger: 1200, // ms something opened by a finger stays after the finger lifts
  };

  const dash = (name) => name.replace(/[A-Z]/g, (c) => `-${c.toLowerCase()}`);

  function css() {
    const lines = [
      `--tint-color: light-dark(${tintColor.join(", ")});`,
      ...Object.entries({ ...color, ...derived }).map(([name, [light, dark]]) => `--${name}: light-dark(${light}, ${dark});`),
      ...Object.entries(type).map(([name, [weight, size, leading]]) => `--${name}: ${weight} ${sizeCSS(size)}/${leading} ${FAMILY};`),
      ...space.map((points) => `--s${points}: ${points}px;`),
      ...Object.entries(height).map(([name, [points]]) => `--h-${name}: ${rem(points)};`),
      ...Object.entries(icon).map(([name, points]) => `--icon-${name}: ${rem(points)};`),
      `--flip: ${FLIP}; --ink-light: ${INK[0]}; --ink-dark: ${INK[1]}; --over: ${OVER.nearer}; --over-end: ${OVER.ends[1]};`,
      "--outline: transparent;",
      `--capsule: ${capsuleRatio};`,
      ...Object.entries(page.type).map(([name, [weight, size, leading]]) => `--page-${name}: ${weight} ${roomy(size)}/${leading} ${FAMILY};`),
      `--frame-rim: light-dark(${page.frame.rim.join(", ")}); --frame-body: light-dark(${page.frame.body.join(", ")});`,
      `--page-tracking: ${page.tracking}em; --page-width: ${rem(page.width)}; --page-gap: ${roomy(page.gap)};`,
    ];
    // Worked out again on every element, so setting --tint-color on any of them recolours what is inside it.
    const raised = [...Object.entries(more).map(([name, [light, dark]]) => `--${name}: light-dark(${light}, ${dark});`),
      `--flip: ${FLIP_MORE}; --ink-light: ${INK_MORE[0]}; --ink-dark: ${INK_MORE[1]}; --over: ${OVER_MORE.nearer}; --over-end: ${OVER_MORE.end}; --outline: var(--line);`].join(" ");
    return `:root { color-scheme: light dark;\n  ${lines.join("\n  ")}\n}\n:root[data-theme=light] { color-scheme: light; } :root[data-theme=dark] { color-scheme: dark; }\n`
      + `@media (prefers-contrast: more) { :root { ${raised} } }\n:root[data-contrast=more] { ${raised} }\n`
      // An iPhone passes its text size on only through its own text styles, so there the page starts from one.
      + "@supports (font: -apple-system-body) and (-webkit-touch-callout: none) { :root { font: -apple-system-body; } }\n"
      + `@supports (color: oklch(from light-dark(#000, #fff) calc(l + min(c, .2)) c h)) and (color: color(from red xyz-d65 x y z)) {\n  * {\n    ${derivedCSS()}\n  }\n}\n`;
  }

  /** The same values for an app: Sources/MuUI/Generated/DS.swift in muukii/mu-ui, which compiles it. */
  function swift() {
    const camel = (name) => name.replace(/-(.)/g, (_, c) => c.toUpperCase());
    const hex = (value) => `0x${value.slice(1).toUpperCase()}`;
    const pair = (name, [light, dark]) => `Color(light: ${hex(light)}, dark: ${hex(dark)}${more[name] ? `, moreLight: ${hex(more[name][0])}, moreDark: ${hex(more[name][1])}` : ""})`;
    const weights = { 400: ".regular", 500: ".medium", 600: ".semibold", 700: ".bold" };
    return `import SwiftUI

// Made from the page MuDesignSystem (tokens.js). Do not edit here: change the value on the page.

/// The design system's values.
public enum DS {
  public enum Colors {
    /// Where tintColor starts. Change it for part of an app, or all of it, with \`.tintColor(_:)\`.
    public static let tintColor = Color(light: ${hex(tintColor[0])}, dark: ${hex(tintColor[1])})
${Object.entries(color).map(([name, [light, dark]]) => `    public static let ${camel(name)} = ${pair(name, [light, dark])}`).join("\n")}
  }

  /// The system's own text styles in this system's weights, so every size follows Dynamic Type.
  public enum Fonts {
${Object.entries(type).map(([name, [weight, , , , style]]) => `    public static let ${name} = Font.system(.${style}, weight: ${weights[weight]})`).join("\n")}
  }

  public enum Space {
${space.map((value) => `    public static let s${value}: CGFloat = ${value}`).join("\n")}
  }

  /// Use with \`.rect(cornerRadius:style: .continuous)\`; for a capsule, \`Capsule(style: .continuous)\`.
  public enum Corner {
${Object.entries(corner).filter(([, [radius]]) => radius !== Infinity).map(([name, [radius]]) => `    public static let ${name}: CGFloat = ${radius}`).join("\n")}
    /// The corner of a shape \`gap\` points inside another's corner: both turn around one centre.
    /// From iOS 26, \`.containerShape(_:)\` on the outer view and \`ConcentricRectangle\` inside do this.
    public static func concentric(in outer: CGFloat, gap: CGFloat, least: CGFloat = mark) -> CGFloat {
      max(outer - gap, least)
    }
  }

  /// At the normal text size. A view multiplies them by its own
  /// \`@ScaledMetric(relativeTo: .subheadline) private var scale: CGFloat = 1\`, so that they grow with its text.
  public enum Height {
${Object.entries(height).map(([name, [value]]) => `    public static let ${name}: CGFloat = ${value}`).join("\n")}
  }

  public enum Motion {
${["open", "close", "press"].map((name) => `    public static let ${name} = Animation.interpolatingSpring(duration: ${motion[name].duration}, bounce: ${motion[name].bounce}, initialVelocity: ${motion[name].push})`).join("\n")}
    public static let openDelay = Duration.milliseconds(${motion.openDelay})
    public static let touchLinger = Duration.milliseconds(${motion.touchLinger})
  }
}

extension EnvironmentValues {
  @Entry public var tintColor: Color = DS.Colors.tintColor
}

extension View {
  /// Recolours everything emphasised inside: this system's components, and the system's own controls.
  /// SwiftUI has no way to read \`.tint\` back, and the text on a tint depends on it, so set it here.
  public func tintColor(_ color: Color) -> some View {
    environment(\\.tintColor, color).tint(color)
  }
}

extension DS {
  /// The colours worked out from the tint, so that any tint stays readable.
  /// In a view: \`@Environment(\\.self) private var environment\`, then \`DS.Tint(environment)\`.
  public struct Tint: Sendable {
    /// The tint as it was picked, text on it, a quiet face, and text in the tint.
    public let color, on, fill, ink: Color
    /// What lies above content: its face, the light on its edge, and the line around it.
    public let float, rim, edge: Color

    public init(_ environment: EnvironmentValues) {
      self.init(
        environment.tintColor,
        resolved: environment.tintColor.resolve(in: environment),
        ground: DS.Colors.ground.resolve(in: environment),
        dark: environment.colorScheme == .dark,
        more: environment.colorSchemeContrast == .increased
      )
    }

    init(_ color: Color, resolved: Color.Resolved, ground: Color.Resolved, dark: Bool, more: Bool) {
      let tint = Lab(resolved), ground = Lab(ground)
      let chroma = hypot(tint.a, tint.b)
      // Darkened yellow looks olive, so yellows turn towards orange on the way down.
      let angle = atan2(tint.b, tint.a) * 180 / .pi
      let hue = angle < 0 ? angle + 360 : angle
      // In steps with a type each: as one sum it takes some compilers too long.
      let yellow: Double = max(0, 1 - abs(hue - ${GOLD.hue}) / ${GOLD.reach})
      let turned: Double = (hue - ${GOLD.turn} * yellow) * Double.pi / 180
      /// A deep shade: from a grey, for a tint without colour, to a full one.
      func floating(from grey: Double, to full: Double) -> Color {
        let lightness = grey + min(chroma / ${DEEP.full}, 1) * (full - grey)
        let kept = chroma * min(1, lightness / max(tint.l, 0.01))
        return Lab(l: lightness, a: kept * cos(turned), b: kept * sin(turned)).color
      }
      self.color = color
      // White as long as it is seen better than black. With Increase Contrast on, whichever has the higher ratio.
      on = tint.luminance < (more ? ${FLIP_MORE} : ${FLIP}) ? .white : .black
      let share = dark ? ${FILL[1]} : ${FILL[0]}
      fill = Lab(
        l: ground.l + (tint.l - ground.l) * share,
        a: ground.a + (tint.a - ground.a) * share,
        b: ground.b + (tint.b - ground.b) * share
      ).color
      ink = Lab(l: dark ? max(tint.l, more ? ${INK_MORE[1]} : ${INK[1]}) : min(tint.l, more ? ${INK_MORE[0]} : ${INK[0]}), a: tint.a, b: tint.b).color
${["float", "rim", "edge"].map((name) => `      ${name} = floating(from: dark ? ${lightness(derived[name][1])} : ${lightness(derived[name][0])}, to: ${DEEP.to[name]})`).join("\n")}
    }
  }

  /// Oklab, for the sums above.
  private struct Lab {
    var l, a, b: Double

    init(l: Double, a: Double, b: Double) {
      (self.l, self.a, self.b) = (l, a, b)
    }

    init(_ color: Color.Resolved) {
      let (red, green, blue) = (Double(color.linearRed), Double(color.linearGreen), Double(color.linearBlue))
      let x = cbrt(0.4122214708 * red + 0.5363325363 * green + 0.0514459929 * blue)
      let y = cbrt(0.2119034982 * red + 0.6806995451 * green + 0.1073969566 * blue)
      let z = cbrt(0.0883024619 * red + 0.2817188376 * green + 0.6299787005 * blue)
      l = 0.2104542553 * x + 0.7936177850 * y - 0.0040720468 * z
      a = 1.9779984951 * x - 2.4285922050 * y + 0.4505937099 * z
      b = 0.0259040371 * x + 0.7827717662 * y - 0.8086757660 * z
    }

    private var linear: (red: Double, green: Double, blue: Double) {
      let x = pow(l + 0.3963377774 * a + 0.2158037573 * b, 3)
      let y = pow(l - 0.1055613458 * a - 0.0638541728 * b, 3)
      let z = pow(l - 0.0894841775 * a - 1.2914855480 * b, 3)
      return (
        4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z,
        -1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z,
        -0.0041960863 * x - 0.7034186147 * y + 1.7076147010 * z
      )
    }

    var luminance: Double {
      0.2126 * linear.red + 0.7152 * linear.green + 0.0722 * linear.blue
    }

    var color: Color {
      let (red, green, blue) = linear
      return Color(.sRGBLinear, red: min(max(red, 0), 1), green: min(max(green, 0), 1), blue: min(max(blue, 0), 1))
    }
  }
}

extension View {
  /// An outline for a quiet face, only while Increase Contrast is on.
  public func contrastOutline(_ isOn: Bool = true) -> some View { modifier(ContrastOutline(isOn: isOn)) }
}

private struct ContrastOutline: ViewModifier {
  let isOn: Bool
  @Environment(\\.colorSchemeContrast) private var contrast

  func body(content: Content) -> some View {
    content.overlay {
      if isOn, contrast == .increased { Capsule(style: .continuous).strokeBorder(DS.Colors.line) }
    }
  }
}

extension Color {
  /// Follows light and dark, and Increase Contrast where there is a stronger pair.
  init(light: UInt32, dark: UInt32, moreLight: UInt32? = nil, moreDark: UInt32? = nil) {
    @Sendable func pick(isDark: Bool, isRaised: Bool) -> Color {
      Color(hex: isDark ? (isRaised ? moreDark ?? dark : dark) : (isRaised ? moreLight ?? light : light))
    }
    #if canImport(UIKit)
    self.init(uiColor: UIColor {
      UIColor(pick(isDark: $0.userInterfaceStyle == .dark, isRaised: $0.accessibilityContrast == .high))
    })
    #else
    self.init(nsColor: NSColor(name: nil) {
      let match = $0.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
      return NSColor(pick(
        isDark: match == .darkAqua || match == .accessibilityHighContrastDarkAqua,
        isRaised: match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua
      ))
    })
    #endif
  }

  init(hex: UInt32) {
    self.init(
      red: Double(hex >> 16 & 0xFF) / 255,
      green: Double(hex >> 8 & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255
    )
  }
}
`;
  }

  return { tintColor, tints, color, more, derived, derive, constants: { FLIP, FLIP_MORE, FILL, INK, INK_MORE, DEEP, GOLD, lightness }, type, sizeCSS, page, roomy, icon, space, corner, rounded, concentric, capsuleRatio, avoid, height, motion, css, swift, dash };
});
