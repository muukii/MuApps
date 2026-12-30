import { config } from "../config.js";
import { sampleRecords } from "../sample/library.js";
import { CloudKitSession, signOutButtonID } from "./cloud/cloudkit-session.js";
import { FakeDatabase } from "./cloud/fake-database.js";
import { LibraryZone } from "./cloud/zone.js";
import { placeButton } from "./controls/button.js";
import { Library } from "./library/library.js";
import { LibrarySession } from "./library/session.js";
import { LibraryView } from "./views/library-view.js";
import { PlayerView } from "./views/player-view.js";

const library = new Library();

/** The library that is shown: the sample, or the one in iCloud of the person who is signed in. Null before. */
let session = null;
let cloud = null;
let isSample = false;
/** Whether iCloud ended the sign-in itself. The way to sign in then says so. */
let hasSignInExpired = false;

/** The list that the reader came from, to go back to from a video. */
let listAddress = "#library";

const notice = document.querySelector("#notice");
const welcome = document.querySelector("#welcome");
const side = document.querySelector("#side");

// MARK: - The parts of the page

const libraryView = new LibraryView({ library });
const playerView = new PlayerView({
  library,
  onLeave: () => {
    location.hash = listAddress;
  },
  // A sync gets the same answer from iCloud and leads to the sign-in.
  onSignInExpired: () => {
    if (session && !isSample) sync();
  },
});

const sourceName = document.createElement("span");
const signOut = document.createElement("div");
signOut.id = signOutButtonID;
const syncNow = ActionButton.create({ ...Semantics.button("quiet", "row"), label: "Sync Now", onPress: () => sync() });
const account = document.createElement("div");
account.id = "account";
account.append(sourceName, syncNow.element, signOut);

const search = SearchField.create({
  size: "regular",
  placeholder: "Search",
  label: "Search videos",
  onInput: (text) => libraryView.setQuery(text),
});
document.querySelector("#top").append(
  TopBar.create({
    label: "Verse",
    home: ["Verse", "#library"],
    name: "Verse",
    search: search.element,
    trailing: account,
    onSelect: () => {},
  }).element,
);

placeButton("#show-sample", {
  ...Semantics.button("secondary", "page"),
  label: "Show a Sample Library",
  onPress: () => showSample(),
});

/** The list at the side is made again when the playlists changed: it has no way to change its links. */
let sideLinks = "";
let sideBar = null;
function drawSide() {
  const playlists = library.playlists().map(({ id, name }) => [name, `#playlist/${id}`]);
  const links = JSON.stringify(playlists);
  if (links !== sideLinks || !sideBar) {
    sideLinks = links;
    const groups = [{ items: [["History", "#library"]] }];
    if (playlists.length > 0) groups.push({ title: "Playlists", items: playlists });
    sideBar = SideBar.create({ label: "Library", groups, onSelect: () => {} });
    side.replaceChildren(sideBar.element);
    DesignPlayground.continuousCorners(side);
  }
  sideBar.setCurrent(listAddress);
}
library.addEventListener("change", drawSide);

// MARK: - Where the reader is

/** Shows what the address names: a video, a playlist, or the whole library. */
function show() {
  if (!session) return;
  const [, place, id] = /^#(video|playlist)\/(.+)$/.exec(location.hash) ?? [];
  const video = place === "video" ? library.video(id) : null;
  const playlist = place === "playlist" ? library.playlist(id) : null;

  welcome.hidden = true;
  if (video) {
    libraryView.hide();
    playerView.open(session, video);
  } else {
    // A name that is not in the library, such as a playlist that was deleted, leads to the whole library.
    listAddress = playlist ? location.hash : "#library";
    playerView.close();
    libraryView.show(playlist?.id ?? null);
  }
  document.body.dataset.place = video ? "video" : "list";
  drawSide();
}
window.addEventListener("hashchange", show);

// MARK: - Where the library comes from

function showNotice(text) {
  notice.textContent = text;
  notice.hidden = text === "";
}

/** Puts a library in the place of the one that is shown. What the old one still hears from iCloud is dropped. */
function replaceSession(next) {
  session?.close();
  session = next;
  library.clear();
}

/** Reads what changed and says what the reader should know about the result. */
async function sync() {
  const current = session;
  try {
    await current.refresh();
  } catch (error) {
    // An answer for a library that is no longer shown, such as after a sign-out, says nothing.
    if (current !== session) return;
    if (error.code === "AUTHENTICATION_REQUIRED" && !isSample) {
      // A sign-in lasts half an hour, or two weeks with "Keep me signed in". The next
      // "change" of the account leads to the way to sign in.
      hasSignInExpired = true;
      cloud.signInAgain().catch((error) => {
        if (!cloud.isSignedIn) document.querySelector("#welcome-text").textContent = connectionFailure(error);
      });
      return;
    }
    showNotice(`The library could not be read from iCloud (${error.code ?? error.message}).`);
    return;
  }
  if (current !== session || isSample) return;

  const unreadable = session.unreadableRecords.length;
  if (session.isZoneMissing) {
    showNotice(
      `There is no Verse library in the ${config.environment} environment of iCloud yet. The app makes it when it first syncs. A Debug build of the app uses development, a release build production.`,
    );
  } else if (unreadable > 0) {
    showNotice(`${unreadable === 1 ? "1 record is" : `${unreadable} records are`} in a form that this page does not know, and not shown.`);
  } else {
    showNotice("");
  }

  // The app may have deleted the video that is open. The address then leads to the list.
  const [, openVideo] = /^#video\/(.+)$/.exec(location.hash) ?? [];
  if (openVideo && !library.video(openVideo)) show();
}

async function showSample() {
  const records = await sampleRecords();
  isSample = true;
  replaceSession(new LibrarySession({ zone: new LibraryZone(new FakeDatabase({ records }), { canWrite: true }), library }));
  await session.refresh();
  sourceName.textContent = "Sample";
  syncNow.element.hidden = true;
  showNotice("This is a sample library. Nothing that you change here is kept. To see your own, add an API token to config.js.");
  show();
}

function showWelcome(text, { canSignIn }) {
  replaceSession(null);
  playerView.close();
  libraryView.hide();
  showNotice("");
  sourceName.textContent = "";
  syncNow.element.hidden = true;
  signOut.hidden = true;
  document.querySelector("#welcome-text").textContent = text;
  document.querySelector("#apple-sign-in-button").hidden = !canSignIn;
  welcome.hidden = false;
  document.body.dataset.place = "welcome";
}

/** Shows the library of whoever is signed in, or the way to sign in. */
async function followAccount() {
  if (!cloud.isSignedIn) {
    const text = hasSignInExpired
      ? "iCloud asks you to sign in again."
      : "Sign in with the Apple Account that you use in the Verse app. The page reads your library from iCloud.";
    hasSignInExpired = false;
    showWelcome(text, { canSignIn: true });
    return;
  }
  isSample = false;
  // The first read of a long library takes a while, and Apple's button is gone by now.
  if (!welcome.hidden) document.querySelector("#welcome-text").textContent = "Reading your library from iCloud.";
  const current = new LibrarySession({ zone: new LibraryZone(cloud.database, { canWrite: config.writesToICloud }), library });
  replaceSession(current);
  const environment = config.environment === "production" ? "Production" : "Development";
  sourceName.textContent = config.writesToICloud ? environment : `${environment}, read only`;
  syncNow.element.hidden = false;
  signOut.hidden = false;
  await sync();
  if (current === session) show();
}

/** Why the page could not ask iCloud who is signed in. */
function connectionFailure(error) {
  // An error of CloudKit JS has a code. Without one, Apple's script did not arrive at all.
  if (!error.ckErrorCode) return error.message;
  if (error.ckErrorCode === "NETWORK_ERROR") return "iCloud could not be reached. Check the connection, then load the page again.";
  return `iCloud did not accept the page (${error.ckErrorCode}). Check the API token in config.js and the origins that it allows in CloudKit Console.`;
}

async function start() {
  if (config.apiToken === "") {
    await showSample();
    return;
  }
  showWelcome("Connecting to iCloud.", { canSignIn: false });
  try {
    cloud = await CloudKitSession.connect(config);
  } catch (error) {
    showWelcome(connectionFailure(error), { canSignIn: false });
    return;
  }
  cloud.addEventListener("change", followAccount);
  cloud.addEventListener("failure", (event) => {
    const code = event.detail?.ckErrorCode ?? "UNKNOWN_ERROR";
    if (!cloud.isSignedIn && !isSample) document.querySelector("#welcome-text").textContent = `The sign-in did not finish (${code}). Try again.`;
  });
  await followAccount();
}

// The app may have changed the library while the page was put away.
document.addEventListener("visibilitychange", () => {
  if (document.visibilityState === "visible" && session && !isSample) sync();
});

DesignPlayground.continuousCorners(document.body);
start();
