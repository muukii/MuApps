// The bar at the top: where you are, a search and one more thing at the end.
// Needs tokens.js and DesignPlayground.js.
(function (root, factory) {
  const make = factory(root.DesignPlayground, root.Tokens);
  if (typeof module === "object" && module.exports) module.exports = make;
  else root.TopBar = make;
})(typeof self === "undefined" ? this : self, function (kit, Tokens) {
  "use strict";
  const el = (tag, className, ...children) => { const node = document.createElement(tag); node.className = className; node.append(...children.filter(Boolean)); return node; };

  const properties = (() => {
    const { define, text, list, part, event, other } = typeof Properties === "undefined" ? require("../../properties.js") : Properties;
    return define("TopBar", {
      current: { ...other("One of the addresses", undefined, "The place you are in", "state"), startsAs: "The first link" },
      label: text("Spoken for the links"),
      home: list("What the mark is called, and where it leads", "[label, href]"),
      name: text("Beside the mark, where a sidebar holds the links", ""),
      links: list("The places, each a label and an address", "[[label, href], ...]", []),
      leading: part("Before the mark, such as the button that opens the sidebar"),
      search: part("A search field, which takes the free room"),
      trailing: part("One more thing at the end"),
      onSelect: event("Hears every link before it is followed"),
    });
  })();

  /**
   * `links` is [[label, href], ...] and `current` one of the hrefs. Where a sidebar holds the links, give `name`
   * instead, shown beside the mark, and in `leading` the button that opens the sidebar. `search` is a SearchField's element. `onSelect` hears every link before it is followed, with its href and the event.
   */
  function create(given) {
    const { label, home, name, links, current = given.links?.[0]?.[1], leading, search, trailing, onSelect } = properties.read(given);
    const mark = el("a", "bar-home");
    mark.href = home[1];
    mark.setAttribute("aria-label", home[0]);
    mark.innerHTML = `<svg viewBox="0 0 28 28" aria-hidden="true"><path d="${kit.continuousPath(28, 28, Tokens.corner.small[0])}"/><path transform="translate(6 10)" d="${kit.continuousPath(16, 8, Infinity)}"/></svg>`;
    if (name) mark.append(el("span", "bar-name", name));
    const items = links.map(([title, href]) => { const link = el("a", "", title); link.href = href; return link; });
    const nav = el("nav", "bar-links", ...items);
    nav.setAttribute("aria-label", label);
    [mark, ...items].forEach((link) => link.addEventListener("click", (event) => onSelect(link.getAttribute("href"), event)));

    const setCurrent = (href) => { for (const link of items) if (link.getAttribute("href") === href) link.setAttribute("aria-current", "true"); else link.removeAttribute("aria-current"); };
    setCurrent(current);
    const element = el("div", "bar", el("div", "bar-row", leading, mark, links.length > 0 ? nav : el("span", "bar-gap"), search && el("div", "bar-search", search), trailing));
    element.dataset.slot = "top-bar";
    return { element, setCurrent };
  }

  return { create, properties };
});
