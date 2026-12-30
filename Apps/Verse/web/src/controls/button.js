/**
 * Puts a button of mu-ui where `selector` stands in the page.
 *
 * What a button means comes from `Semantics.button(meaning, place)`; see `../../mu-ui`.
 */
export function placeButton(selector, properties) {
  const placeholder = document.querySelector(selector);
  const made = ActionButton.create(properties);
  made.element.id = placeholder.id;
  placeholder.replaceWith(made.element);
  return made;
}

/** Drawings for buttons, as paths on a grid of 20 by 20. */
export const icons = {
  play: "M7 4.5L15.5 10L7 15.5Z",
  pause: "M7 4.5V15.5M13 4.5V15.5",
  previousLine: "M5 4.5V15.5M15.5 4.5L8.5 10L15.5 15.5Z",
  nextLine: "M15 4.5V15.5M4.5 4.5L11.5 10L4.5 15.5Z",
  back: "M5.2 8.6A5.8 5.8 0 1 1 4.3 11.5M5.2 4.4V8.6H9.4",
  forward: "M14.8 8.6A5.8 5.8 0 1 0 15.7 11.5M14.8 4.4V8.6H10.6",
  loop: "M4.5 9V8A2.5 2.5 0 0 1 7 5.5H15.5M13 3L15.5 5.5L13 8M15.5 11V12A2.5 2.5 0 0 1 13 14.5H4.5M7 12L4.5 14.5L7 17",
  bookmark: "M6 3.5H14V16.5L10 13.5L6 16.5Z",
  leave: "M11.5 4.5L6 10L11.5 15.5",
  follow: "M10 4V16M5.5 11.5L10 16L14.5 11.5",
  remove: "M5.5 5.5L14.5 14.5M14.5 5.5L5.5 14.5",
};
