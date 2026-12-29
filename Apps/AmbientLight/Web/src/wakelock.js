/**
 * Keeps the display awake while the light is on. Browsers release the lock whenever
 * the page is hidden, and some have none.
 */
export class DisplayWakeLock {

  #isWanted = false;
  #lock;

  constructor() {
    document.addEventListener("visibilitychange", () => this.#update());
  }

  setActive(isActive) {
    this.#isWanted = isActive;
    this.#update();
  }

  async #update() {
    if (!this.#isWanted) {
      this.#lock?.release();
      this.#lock = undefined;
      return;
    }
    if (document.visibilityState !== "visible" || (this.#lock && !this.#lock.released)) return;
    try {
      const lock = await navigator.wakeLock?.request("screen");
      if (this.#isWanted) this.#lock = lock;
      else lock?.release();
    } catch {
      // Refused, for example on a low battery.
    }
  }
}
