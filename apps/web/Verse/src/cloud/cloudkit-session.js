import { containerIdentifier } from "../library/schema.js";

const scriptAddress = "https://cdn.apple-cloudkit.com/ck/2/cloudkit.js";

/** CloudKit JS draws Apple's own buttons into the elements with these ids. */
export const signInButtonID = "apple-sign-in-button";
export const signOutButtonID = "apple-sign-out-button";

/** Apple's script is loaded from Apple, when it is needed. Its licence does not let a page carry a copy. */
function loadCloudKit() {
  return new Promise((resolve, reject) => {
    const script = document.createElement("script");
    script.src = scriptAddress;
    script.onload = () => resolve(window.CloudKit);
    script.onerror = () => reject(new Error("CloudKit JS could not be loaded from Apple."));
    document.head.append(script);
  });
}

/**
 * The container of the app in iCloud, and who is signed in to it. It dispatches "change" when
 * somebody signs in or out, and "failure" with the error when a sign-in did not finish.
 */
export class CloudKitSession extends EventTarget {
  #container;
  #userIdentity = null;

  /** Loads CloudKit JS and asks who is signed in: a sign-in of an earlier visit is kept for two weeks. */
  static async connect({ apiToken, environment }) {
    const CloudKit = await loadCloudKit();
    const theme = matchMedia("(prefers-color-scheme: dark)").matches ? "white" : "black";
    CloudKit.configure({
      containers: [
        {
          containerIdentifier,
          environment,
          apiTokenAuth: {
            apiToken,
            persist: true,
            signInButton: { id: signInButtonID, theme },
            signOutButton: { id: signOutButtonID, theme },
          },
        },
      ],
    });

    const session = new CloudKitSession();
    session.#container = CloudKit.getDefaultContainer();
    session.#follow(await session.#container.setUpAuth());
    return session;
  }

  get isSignedIn() {
    return this.#userIdentity !== null;
  }

  /** The private database of the person who is signed in. The library of the app is there. */
  get database() {
    return this.#container.privateCloudDatabase;
  }

  /**
   * For a sign-in that iCloud no longer accepts: forgets it and asks again who is signed in,
   * which ends in Apple's sign-in button. Apple's own sign-out button does the same two steps.
   * Rejects when iCloud cannot be asked: there is no button then.
   */
  async signInAgain() {
    this.#container.signOut();
    await this.#container.setUpAuth();
  }

  #follow(userIdentity) {
    this.#userIdentity = userIdentity ?? null;
    // Each of the two promises settles once. CloudKit JS has a new one for the next time.
    if (this.isSignedIn) {
      this.#container.whenUserSignsOut().then(() => this.#changed(null));
      return;
    }
    this.#container.whenUserSignsIn().then(
      (identity) => this.#changed(identity),
      (error) => {
        // The window of the sign-in closed with an error. CloudKit JS shows its button again and
        // has a new promise for the next try.
        this.#follow(null);
        this.dispatchEvent(new CustomEvent("failure", { detail: error }));
      },
    );
  }

  #changed(userIdentity) {
    this.#follow(userIdentity);
    this.dispatchEvent(new Event("change"));
  }
}
