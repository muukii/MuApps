/** How the page reaches the library in iCloud. See README.md, "Use your own library". */
export const config = {
  /**
   * The API token of the container, from CloudKit Console. It is not a secret: every page that
   * uses CloudKit JS shows it. Without one the page shows a sample library.
   */
  apiToken: "",

  /** "development" is where a Debug build of the app keeps its library, "production" a release build. */
  environment: "development",

  /**
   * Whether the page saves the place in a video and the bookmarks to iCloud. The app stops
   * syncing at a record that it cannot read, so turn this on in "development" first.
   */
  writesToICloud: false,
};
