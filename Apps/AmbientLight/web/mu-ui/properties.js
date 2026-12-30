// The middle layer: what can be set on a component. Properties control the look and the content; they say
// nothing about meaning, which is the job of semantics.js. Every component defines its own with this file, takes
// its start values from there, and refuses what is not on the list.
(function (root, factory) {
  const made = factory();
  if (typeof module === "object" && module.exports) module.exports = made;
  else root.Properties = made;
})(typeof self === "undefined" ? this : self, function () {
  "use strict";

  // What a property is for, in the order they are listed.
  const groups = { look: "Look", state: "State", content: "Content", event: "Event" };
  const NEEDED = Symbol("needed");
  const one = (type, group, start, what, more) => ({ type, group, start, what, ...more });

  /** One of a few values. `start` may be null for none of them. */
  const choice = (values, start, what, group = "look") => one("choice", group, start, what, { values });
  const flag = (what, group = "state", start = false) => one("flag", group, start, what);
  const number = (what, start = null, group = "content") => one("number", group, start, what);
  const text = (what, start = NEEDED) => one("text", "content", start, what);
  /** `form` shows how it is written, such as "[[label, value], ...]". */
  const list = (what, form, start = NEEDED) => one("list", "content", start, what, { form });
  /** Another component, a drawing or any element. */
  const part = (what, start = null) => one("part", "content", start, what);
  const event = (what) => one("event", "event", () => {}, what);
  /** Anything else, with its kind of value in words. */
  const other = (kind, start, what, group = "content") => one(kind, group, start, what);

  /**
   * `spec` is { name: property }. `inspect` names what only the catalogue passes, to slow a component down or
   * to hold it still. Returns `read(given)`: every property, with its start value where none is given.
   */
  function define(component, spec, inspect = {}) {
    const read = (given = {}) => {
      const all = {};
      for (const name of Object.keys(given)) if (!(name in spec) && !(name in inspect)) throw new TypeError(`${component} has no property "${name}"`);
      for (const [name, start] of Object.entries(inspect)) all[name] = given[name] ?? start;
      for (const [name, property] of Object.entries(spec)) {
        const value = given[name] === undefined ? property.start : given[name];
        if (value === NEEDED) throw new TypeError(`${component} needs "${name}"`);
        if (property.type === "choice" && value !== property.start && !property.values.includes(value)) throw new TypeError(`${component}: ${name} is one of ${property.values.join(", ")}, not "${value}"`);
        all[name] = value;
      }
      return all;
    };
    return { component, spec, read };
  }

  /** The value in words, for a list of properties. */
  const say = (value) => (value === NEEDED ? "Needed" : value === null || value === "" ? "None" : typeof value === "function" ? "Nothing" : Array.isArray(value) ? "Empty" : String(value));
  const valuesOf = ({ type, values, form }) => ({ choice: values?.join(", "), flag: "true, false", number: "A number", text: "Text", list: form, part: "An element", event: "A function" })[type] ?? type;
  /** [name, group, what it decides, values, start], look first. */
  const rows = ({ spec }) => Object.keys(groups).flatMap((group) => Object.entries(spec).filter(([, property]) => property.group === group)
    .map(([name, property]) => [name, groups[group], property.what, valuesOf(property), property.startsAs ?? say(property.start)]));

  return { choice, flag, number, text, list, part, event, other, define, rows, groups, NEEDED };
});
