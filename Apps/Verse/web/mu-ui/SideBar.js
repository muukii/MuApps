// Every place there is, in one list at the side. Needs nothing but native links.
(function (root, factory) {
  const make = factory();
  if (typeof module === "object" && module.exports) module.exports = make;
  else root.SideBar = make;
})(typeof self === "undefined" ? this : self, function () {
  "use strict";
  const el = (tag, className, ...children) => { const node = document.createElement(tag); if (className) node.className = className; node.append(...children.filter(Boolean)); return node; };

  const properties = (() => {
    const { define, flag, text, list, event, other } = typeof Properties === "undefined" ? require("../../properties.js") : Properties;
    return define("SideBar", {
      across: flag("Links side by side where there is room, for a list above what it opens", "look"),
      current: other("One of the addresses", null, "The place you are in", "state"),
      label: text("Spoken for the list"),
      groups: list("Groups of links, each with a title. One without a title comes first", "[{ title, items: [[label, href], ...] }, ...]"),
      onSelect: event("Hears every link before it is followed"),
    });
  })();

  /**
   * `groups` is [{ title, items: [[label, href], ...] }, ...]; a group without a title comes first and holds
   * the main places. `onSelect` hears every link before it is followed, with its href and the event.
   */
  function create(given) {
    const { label, groups, current, across, onSelect } = properties.read(given);
    const links = new Map();
    const element = el("nav", across ? "side across" : "side", ...groups.map(({ title, items }, i) => {
      const list = el("ul", "side-list", ...items.map(([name, href]) => {
        const link = el("a", "side-link", name);
        link.href = href;
        link.dataset.corner = "8";
        link.addEventListener("click", (event) => onSelect(href, event));
        links.set(href, link);
        return el("li", "", link);
      }));
      const heading = title && el("p", "side-title", title);
      if (heading) list.setAttribute("aria-label", title);
      return el("div", "side-group", heading, list);
    }));
    element.setAttribute("aria-label", label);
    element.dataset.slot = "side-bar";

    /** Marks one link, and brings it into view inside the list without moving the page. */
    function setCurrent(href) {
      for (const [to, link] of links) if (to === href) link.setAttribute("aria-current", "page"); else link.removeAttribute("aria-current");
      const link = links.get(href), box = element.closest("[data-scrolls]");
      if (!link || !box) return;
      const at = link.getBoundingClientRect(), room = box.getBoundingClientRect();
      if (at.top < room.top + 40) box.scrollTop += at.top - room.top - 40;
      else if (at.bottom > room.bottom - 40) box.scrollTop += at.bottom - room.bottom + 40;
    }
    setCurrent(current);
    return { element, setCurrent };
  }

  return { create, properties };
});
