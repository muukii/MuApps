import { skyEphemeris } from "../sky/ephemeris.js";
import { skySummary } from "../sky/moment.js";
import { placeButton } from "./button.js";

const dialog = document.querySelector("#settings");

/** The place the sky is seen from, how location is used, and support. */
export class Settings {

  #clock;
  #place;
  #useLocation;

  constructor({ clock, place, onClose }) {
    this.#clock = clock;
    this.#place = place;
    placeButton("#close-settings", {
      ...Semantics.button("secondary", "box"), label: "Done", onPress: () => dialog.close(),
    });
    this.#useLocation = placeButton("#use-location", {
      ...Semantics.button("primary", "box"), label: "Use My Location", onPress: () => place.update(),
    });
    const policy = placeButton("#privacy-policy", {
      ...Semantics.button("quiet", "row"), label: "Privacy Policy",
      href: "https://muukii.craft.me/QsAqRHnuZRwvOW",
    }).button;
    policy.target = "_blank";
    policy.rel = "noopener";
    placeButton("#contact-support", {
      ...Semantics.button("quiet", "row"), label: "Contact Support",
      href: "mailto:muukii.app@gmail.com",
    });
    place.addEventListener("change", () => this.#update());
    dialog.addEventListener("close", onClose);
    // A click beside the dialog lands on the dialog itself.
    dialog.addEventListener("click", (event) => {
      if (event.target === dialog && !isInside(event)) dialog.close();
    });
  }

  get isOpen() {
    return dialog.open;
  }

  open() {
    this.#update();
    dialog.showModal();
  }

  close() {
    dialog.close();
  }

  #update() {
    const { coordinate, isEstimated, isDenied } = this.#place;
    const sky = skyEphemeris(this.#clock.skyTimeAt(Date.now()), coordinate);
    setText("#sky-summary", skySummary(sky));
    setText("#place", isEstimated
      ? "Place estimated from your time zone"
      : `Your approximate location: ${degrees(coordinate.latitude, "N", "S")}, ${degrees(coordinate.longitude, "E", "W")}`);
    // Once refused, only the browser's settings can allow it again.
    this.#useLocation.element.hidden = !isEstimated || isDenied;
    setText("#location-note", isDenied
      ? "Location is off for this page, so the sky is estimated from your time zone. Sunrise, sunset and the moon may be off. You can allow location in your browser's settings."
      : "Dusklit uses your approximate location to follow the sky above you. The calculation happens in this browser, and your location never leaves it.");
  }
}

function setText(selector, text) {
  document.querySelector(selector).textContent = text;
}

const degrees = (value, positive, negative) =>
  `${Math.abs(value).toFixed(1)}° ${value < 0 ? negative : positive}`;

function isInside({ clientX, clientY }) {
  const { left, right, top, bottom } = dialog.getBoundingClientRect();
  return clientX >= left && clientX <= right && clientY >= top && clientY <= bottom;
}
