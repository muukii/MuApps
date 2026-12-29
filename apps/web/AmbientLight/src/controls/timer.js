const row = document.querySelector("#timer");
const remaining = document.querySelector("#remaining");
const presets = [["15 min", 15], ["30 min", 30], ["1 hour", 60]];

/**
 * Turns the light off after a while.
 *
 * It keeps the time of its end instead of counting, so a page that slept in the
 * background is right as soon as it is back.
 */
export class LightTimer {

  #endTime = null;
  #timeout;
  #startButtons;
  #stopButton;

  constructor({ onUse, onEnd }) {
    this.onEnd = onEnd;
    this.#startButtons = presets.map(([label, minutes]) => ActionButton.create({
      ...Semantics.button("secondary", "box"),
      label,
      onPress: () => {
        this.#start(minutes * 60_000);
        this.#stopButton.button.focus({ preventScroll: true });
        onUse();
      },
    }));
    this.#stopButton = ActionButton.create({
      ...Semantics.button("secondary", "box"),
      label: "Stop Timer",
      onPress: () => {
        this.#stop();
        this.#startButtons[0].button.focus({ preventScroll: true });
        onUse();
      },
    });
    row.append(...[...this.#startButtons, this.#stopButton].map(({ element }) => element));
    this.#showButtons();
    document.addEventListener("visibilitychange", () => this.#check());
  }

  draw(now) {
    if (this.#endTime === null) return;
    const seconds = Math.max(Math.ceil((this.#endTime - now) / 1_000), 0);
    const parts = [Math.floor(seconds / 60) % 60, seconds % 60].map((part) => String(part).padStart(2, "0"));
    const text = seconds >= 3_600 ? `${Math.floor(seconds / 3_600)}:${parts.join(":")}` : parts.join(":");
    if (remaining.textContent !== text) remaining.textContent = text;
  }

  #start(duration) {
    this.#endTime = Date.now() + duration;
    this.#showButtons();
    this.#check();
  }

  #stop() {
    clearTimeout(this.#timeout);
    this.#endTime = null;
    this.#showButtons();
  }

  #showButtons() {
    const isRunning = this.#endTime !== null;
    for (const { element } of this.#startButtons) element.hidden = isRunning;
    this.#stopButton.element.hidden = !isRunning;
    remaining.hidden = !isRunning;
  }

  #check() {
    if (this.#endTime === null) return;
    clearTimeout(this.#timeout);
    const left = this.#endTime - Date.now();
    if (left <= 0) {
      this.#stop();
      this.onEnd();
    } else {
      this.#timeout = setTimeout(() => this.#check(), left);
    }
  }
}
