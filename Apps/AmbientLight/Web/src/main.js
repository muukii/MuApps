import { placeButton } from "./controls/button.js";
import { LookPicker } from "./controls/looks.js";
import { TimeRuler } from "./controls/ruler.js";
import { Settings } from "./controls/settings.js";
import { LightTimer } from "./controls/timer.js";
import { LightStage } from "./light/stage.js";
import { SkyClock } from "./sky/clock.js";
import { ObserverPlace } from "./sky/place.js";
import { browserStorage } from "./storage.js";
import { DisplayWakeLock } from "./wakelock.js";

const lookKey = "dusklit.look";
const introductionKey = "dusklit.hasSeenIntroduction";

/** A round button on the light itself. It is used with a finger, so it is as large as one needs. */
const onLight = { ...Semantics.button("secondary", "over"), size: "large", iconOnly: true };

const element = (id) => document.getElementById(id);
const [stageButton, controls, panelLooks, grabber] =
  ["stage", "controls", "looks", "grabber"].map(element);

try {
  start();
} catch (error) {
  console.error(error);
  element("failure").hidden = false;
}

function start() {
  const storedLook = browserStorage.read(lookKey);
  const look = {
    form: storedLook?.form === "sides" ? "sides" : "edge",
    frame: storedLook?.frame === "capsule" ? "capsule" : "fullScreen",
  };
  const place = new ObserverPlace(browserStorage);
  const clock = new SkyClock(place.coordinate);
  const stage = new LightStage([...stageButton.querySelectorAll("canvas")]);
  const wakeLock = new DisplayWakeLock();
  const reducedMotion = matchMedia("(prefers-reduced-motion: reduce)");

  let isResting = false;
  let hasSeenIntroduction = browserStorage.read(introductionKey) === true;

  // MARK: - The controls come and go

  let hideTimeout;
  const isRaised = () => !panelLooks.inert;

  function setControlsVisible(isVisible) {
    clearTimeout(hideTimeout);
    if (!isVisible && controls.contains(document.activeElement)) {
      stageButton.focus({ preventScroll: true });
    }
    controls.inert = !isVisible;
    stageButton.setAttribute("aria-expanded", isVisible);
    if (isVisible) {
      drawPictures();
      keepControls();
    }
  }

  /** Lets the controls stay for a while from now, or as long as they are in use. */
  function keepControls(isInUse = false) {
    clearTimeout(hideTimeout);
    if (controls.inert || isInUse || settings.isOpen) return;
    hideTimeout = setTimeout(() => {
      // Someone on a keyboard may still be reading.
      if (controls.querySelector(":focus-visible")) keepControls();
      else setControlsVisible(false);
      // Raised, the controls are being read and chosen from, which takes longer.
    }, isRaised() ? 15_000 : 6_000);
  }

  function setRaised(isRaisedNow) {
    panelLooks.inert = !isRaisedNow;
    grabber.setAttribute("aria-expanded", isRaisedNow);
    keepControls();
  }

  stageButton.addEventListener("click", () => setControlsVisible(controls.inert));
  controls.addEventListener("pointermove", () => keepControls());
  controls.addEventListener("click", () => keepControls());
  addEventListener("keydown", (event) => {
    if (isResting || !hasSeenIntroduction || settings.isOpen) return;
    if (event.key === "Escape") {
      setControlsVisible(false);
    } else if (!event.metaKey && !event.ctrlKey && !event.altKey) {
      // Return and Space press the light itself when it has the focus.
      const pressesLight = document.activeElement === stageButton && ["Enter", " "].includes(event.key);
      if (controls.inert && !pressesLight) setControlsVisible(true);
      else keepControls();
    }
  });

  {
    // A click toggles the panel, and a pull moves it the way it goes.
    let startY;
    let wasPulled = false;
    grabber.addEventListener("pointerdown", (event) => {
      startY = event.clientY;
      wasPulled = false;
      grabber.setPointerCapture(event.pointerId);
    });
    grabber.addEventListener("pointermove", (event) => {
      if (startY === undefined || wasPulled || Math.abs(event.clientY - startY) < 12) return;
      wasPulled = true;
      setRaised(event.clientY < startY);
    });
    grabber.addEventListener("pointerup", () => { startY = undefined; });
    grabber.addEventListener("click", () => {
      if (!wasPulled) setRaised(!isRaised());
      wasPulled = false;
    });
  }

  // MARK: - What the controls change

  const picker = new LookPicker(look, (chosen) => {
    browserStorage.write(lookKey, chosen);
    stage.show(chosen, Date.now());
    drawPictures();
  });
  const ruler = new TimeRuler(clock, (isMoving) => {
    keepControls(isMoving);
    if (!isMoving) drawPictures();
  });
  const settings = new Settings({ clock, place, onClose: () => keepControls() });
  const timer = new LightTimer({
    onUse: () => keepControls(),
    onEnd() {
      if (settings.isOpen) settings.close();
      setControlsVisible(false);
      setResting(true);
    },
  });

  placeButton("#open-settings", {
    ...onLight,
    label: "Settings",
    icon: "M8.6 4.7L8.8 2.8L11.2 2.8L11.4 4.7L12.8 5.3L14.3 4.1L15.9 5.7L14.8 7.3L15.3 8.6L17.3 8.8L17.3 11.2L15.3 11.4L14.8 12.8L15.9 14.3L14.3 15.9L12.8 14.8L11.4 15.3L11.2 17.3L8.8 17.3L8.6 15.3L7.3 14.8L5.7 15.9L4.1 14.3L5.3 12.8L4.7 11.4L2.8 11.2L2.8 8.8L4.7 8.6L5.3 7.3L4.1 5.7L5.7 4.1L7.3 5.3ZM7.7 10A2.3 2.3 0 1 0 12.3 10A2.3 2.3 0 1 0 7.7 10Z",
    onPress() {
      settings.open();
      keepControls();
    },
  });
  place.addEventListener("change", () => {
    clock.place = place.coordinate;
    drawPictures();
  });

  {
    const button = placeButton("#fullscreen", {
      ...onLight,
      label: "Full screen",
      icon: "M7.5 3.5H3.5V7.5M12.5 3.5H16.5V7.5M7.5 16.5H3.5V12.5M12.5 16.5H16.5V12.5",
      onPress() {
        const change = document.fullscreenElement
          ? document.exitFullscreen() : document.documentElement.requestFullscreen();
        change.catch(() => { button.element.hidden = true; });
      },
    });
    button.element.hidden = !document.fullscreenEnabled;
    document.addEventListener("fullscreenchange", () => {
      button.setLabel(document.fullscreenElement ? "Leave full screen" : "Full screen");
    });
  }

  // MARK: - The end of the timer

  function setResting(isRestingNow) {
    isResting = isRestingNow;
    element("rest").hidden = !isResting;
    wakeLock.setActive(!isResting);
    if (isResting) element("rest").focus();
    else requestAnimationFrame(drawFrame);
  }

  element("rest").addEventListener("click", () => {
    setResting(false);
    setControlsVisible(true);
  });

  // MARK: - Drawing

  function display() {
    // The controls are padded by the safe area, which only CSS can tell.
    const { paddingTop, paddingRight, paddingBottom, paddingLeft } = getComputedStyle(controls);
    return {
      width: innerWidth,
      height: innerHeight,
      insets: {
        top: parseFloat(paddingTop), right: parseFloat(paddingRight),
        bottom: parseFloat(paddingBottom), left: parseFloat(paddingLeft),
      },
    };
  }

  function drawPictures() {
    const now = Date.now();
    picker.drawPictures({
      now, skyTime: clock.skyTimeAt(now), place: place.coordinate, display: display(),
    });
  }
  addEventListener("resize", drawPictures);

  let lastFrame = -Infinity;
  let lastSize = "";

  function drawFrame(timestamp) {
    if (isResting) return;
    requestAnimationFrame(drawFrame);

    // The light moves slowly, so 30 frames a second are enough. Without motion only
    // the sky itself changes.
    const now = Date.now();
    const size = `${innerWidth} ${innerHeight}`;
    const isStill = reducedMotion.matches && !clock.isMoving && !stage.isFading(now) && size === lastSize;
    if (timestamp - lastFrame < (isStill ? 1_000 : 1_000 / 30) - 4) return;
    lastFrame = timestamp;
    lastSize = size;

    stage.draw({
      now,
      lightTime: clock.lightTimeAt(now),
      place: place.coordinate,
      display: display(),
      motionTime: reducedMotion.matches ? 0 : clock.motionTimeAt(now),
    });
    if (!controls.inert) {
      ruler.draw(now);
      timer.draw(now);
    }
  }

  // MARK: - Start

  stage.show(look, Date.now());
  requestAnimationFrame(drawFrame);
  wakeLock.setActive(true);

  if (hasSeenIntroduction) {
    // The introduction explains the light before the browser asks for location.
    place.update();
    setControlsVisible(true);
  } else {
    element("introduction").hidden = false;
    placeButton("#begin", {
      ...Semantics.button("primary", "page"),
      label: "Begin",
      onPress() {
        hasSeenIntroduction = true;
        browserStorage.write(introductionKey, true);
        element("introduction").hidden = true;
        place.update();
        setControlsVisible(true);
      },
    });
  }
  DesignPlayground.continuousCorners();
}
