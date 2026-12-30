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
