/** Values kept in this browser. Private windows may refuse them, which is fine. */
export const browserStorage = {
  read(key) {
    try {
      return JSON.parse(localStorage.getItem(key));
    } catch {
      return null;
    }
  },
  write(key, value) {
    try {
      localStorage.setItem(key, JSON.stringify(value));
    } catch {
      // The choice lasts until the page closes.
    }
  },
};
