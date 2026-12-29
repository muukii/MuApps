import { clamp } from "../sky/math.js";
import { reach } from "../sky/path.js";
import { placeButton } from "./button.js";

const hour = 3_600_000;
const quarter = hour / 4;
const pointsPerHour = 48;

const hourFormat = new Intl.DateTimeFormat(undefined, { hour: "numeric" });
const timeFormat = new Intl.DateTimeFormat(undefined, { hour: "numeric", minute: "2-digit" });
const spokenFormat = new Intl.DateTimeFormat(undefined, {
  weekday: "long", hour: "numeric", minute: "2-digit",
});

const offsetFor = (shift) => (shift + reach) / hour * pointsPerHour;
const shiftAt = (offset) => clamp(offset / pointsPerHour * hour - reach, -reach, reach);

/**
 * Moves the sky to another time, by dragging a ruler of the hours.
 *
 * The ruler is a native scroller, so it follows the finger, coasts and can be
 * caught again like any other. Its marks lie at real clock times and pass under a
 * fixed line, which points at the time the light shows. Later is lower, as in a
 * calendar.
 */
export class TimeRuler {

  #clock;
  #onUse;
  #scroller = document.querySelector("#ruler-scroller");
  #canvas = document.querySelector("#ruler canvas");
  #day = document.querySelector("#time-day");
  #time = document.querySelector("#time-clock");
  #now = placeButton("#now", {
    ...Semantics.button("secondary", "over"),
    size: "large",
    label: "Now",
    icon: "M7.5 5L3.3 9.2L7.5 13.4M3.3 9.2H11.7A4.15 4.15 0 0 1 11.7 17.5H10",
    onPress: () => this.#returnToNow(),
  });
  #nowPlace = document.querySelector("#now-place");
  #restTimer;
  /** Browsers also report a scroll after a layout, which means nothing. */
  #isUsed = false;

  /**
   * @param {(isMoving: boolean) => void} onUse Called on each use with whether the
   *   ruler is still moving.
   */
  constructor(clock, onUse) {
    this.#clock = clock;
    this.#onUse = onUse;
    const scroller = this.#scroller;

    new ResizeObserver(() => {
      document.querySelector("#ruler-length").style.height =
        `${offsetFor(reach) + scroller.clientHeight}px`;
      if (!this.#isUsed) scroller.scrollTop = offsetFor(clock.shift);
    }).observe(scroller);

    for (const event of ["pointerdown", "wheel", "touchstart"]) {
      scroller.addEventListener(event, () => { this.#isUsed = true; }, { passive: true });
    }
    scroller.addEventListener("scroll", () => {
      if (!this.#isUsed) return;
      clock.shift = shiftAt(scroller.scrollTop);
      onUse(true);
      clearTimeout(this.#restTimer);
      this.#restTimer = setTimeout(() => this.#settle(), 160);
    });

    this.#handleMouseDrag();
    scroller.addEventListener("keydown", (event) => {
      const step = {
        ArrowDown: hour / 2, ArrowRight: hour / 2, ArrowUp: -hour / 2, ArrowLeft: -hour / 2,
        PageDown: 3 * hour, PageUp: -3 * hour,
      }[event.key];
      if (step === undefined) return;
      event.preventDefault();
      this.#move(clock.shift + step, "instant");
    });
  }

  draw(now) {
    const skyTime = this.#clock.skyTimeAt(now);
    this.#setText(this.#day, relativeDay(skyTime, now));
    this.#setText(this.#time, timeFormat.format(skyTime));
    this.#nowPlace.classList.toggle("absent", !this.#clock.isShifted);

    const spoken = spokenFormat.format(skyTime);
    if (this.#scroller.getAttribute("aria-valuetext") !== spoken) {
      this.#scroller.setAttribute("aria-valuetext", spoken);
      this.#scroller.setAttribute("aria-valuemin", -24);
      this.#scroller.setAttribute("aria-valuemax", 24);
      this.#scroller.setAttribute("aria-valuenow", (this.#clock.shift / hour).toFixed(2));
    }
    this.#drawMarks(skyTime);
  }

  #setText(element, text) {
    if (element.textContent !== text) element.textContent = text;
  }

  #returnToNow() {
    this.#move(0, matchMedia("(prefers-reduced-motion: reduce)").matches ? "instant" : "smooth");
    // The button leaves, and must not take the focus with it.
    if (document.activeElement === this.#now.button) this.#scroller.focus({ preventScroll: true });
  }

  #move(shift, behavior) {
    this.#isUsed = true;
    this.#scroller.scrollTo({ top: offsetFor(clamp(shift, -reach, reach)), behavior });
  }

  /** Lets the ruler come to rest on the present when it stops close to it. */
  #settle() {
    if (this.#scroller.classList.contains("grabbed")) return;
    const distance = Math.abs(this.#scroller.scrollTop - offsetFor(0));
    if (distance >= 0.5 && distance < pointsPerHour / 6) {
      this.#move(0, "smooth");
      return;
    }
    if (distance < 0.5) this.#clock.shift = 0;
    this.#isUsed = false;
    this.#onUse(false);
  }

  /** A mouse does not drag a scroller by itself. */
  #handleMouseDrag() {
    const scroller = this.#scroller;
    let start;
    scroller.addEventListener("pointerdown", (event) => {
      if (event.pointerType !== "mouse" || event.button !== 0) return;
      start = { y: event.clientY, top: scroller.scrollTop };
      scroller.setPointerCapture(event.pointerId);
      scroller.classList.add("grabbed");
    });
    scroller.addEventListener("pointermove", (event) => {
      if (start) scroller.scrollTop = start.top + start.y - event.clientY;
    });
    for (const name of ["pointerup", "pointercancel"]) {
      scroller.addEventListener(name, () => {
        if (!start) return;
        start = undefined;
        scroller.classList.remove("grabbed");
        this.#settle();
      });
    }
  }

  /** One mark for each quarter of an hour around `skyTime`. */
  #drawMarks(skyTime) {
    const canvas = this.#canvas;
    const { clientWidth: width, clientHeight: height } = canvas;
    const scale = devicePixelRatio;
    if (canvas.width !== Math.round(width * scale) || canvas.height !== Math.round(height * scale)) {
      canvas.width = Math.round(width * scale);
      canvas.height = Math.round(height * scale);
    }
    const context = canvas.getContext("2d");
    context.setTransform(scale, 0, 0, scale, 0, 0);
    context.clearRect(0, 0, width, height);
    context.fillStyle = "#fff";
    context.font = "500 11px system-ui, sans-serif";
    context.textAlign = "center";
    context.textBaseline = "middle";

    const range = height / 2 / pointsPerHour * hour;
    // Every time zone is offset from UTC by whole quarters of an hour.
    for (let time = Math.ceil((skyTime - range) / quarter) * quarter; time <= skyTime + range; time += quarter) {
      const y = height / 2 + (time - skyTime) / hour * pointsPerHour;
      // Fades toward both ends, where the hours come from and go to.
      const opacity = Math.min(1, 3 * (1 - Math.abs(2 * y / height - 1)));
      const date = new Date(time);
      const isHour = date.getMinutes() === 0;

      if (isHour && date.getHours() % 3 === 0) {
        context.globalAlpha = opacity;
        context.fillText(hourFormat.format(date), width / 2, y, width - 4);
      } else {
        context.globalAlpha = (isHour ? 0.8 : 0.4) * opacity;
        const length = isHour ? 16 : 8;
        context.fillRect((width - length) / 2, y - 0.75, length, 1.5);
      }
    }
  }
}

function relativeDay(skyTime, now) {
  if (new Date(skyTime).toDateString() === new Date(now).toDateString()) return "";
  return skyTime < now ? "Yesterday" : "Tomorrow";
}
