// The place whose sky Dusklit shows. A port of `ObserverLocation.swift`.

const storageKey = "dusklit.place";

/**
 * The sky needs only a rough position, so this keeps a tenth of a degree. The last
 * known place is stored in this browser to show the right sky immediately at the
 * next visit. Until a place is known, or when location is not allowed, the time
 * zone stands in for it.
 */
export class ObserverPlace extends EventTarget {

  /** @type {{latitude: number, longitude: number}} */
  coordinate;
  /** Whether `coordinate` stands in for a place that is not known. */
  isEstimated;
  isDenied = false;

  constructor(storage) {
    super();
    this.storage = storage;
    const known = storage.read(storageKey);
    this.coordinate = isCoordinate(known) ? known : estimatedPlace();
    this.isEstimated = !isCoordinate(known);
  }

  /** Asks for permission the first time, and refreshes the place afterwards. */
  update() {
    navigator.geolocation?.getCurrentPosition(
      ({ coords }) => {
        this.coordinate = {
          latitude: Math.round(coords.latitude * 10) / 10,
          longitude: Math.round(coords.longitude * 10) / 10,
        };
        this.isEstimated = false;
        this.isDenied = false;
        this.storage.write(storageKey, this.coordinate);
        this.dispatchEvent(new Event("change"));
      },
      (error) => {
        // Otherwise the last known or estimated place stays; the next visit tries
        // again.
        if (error.code !== error.PERMISSION_DENIED) return;
        // Location was turned off, so forget the place it gave.
        this.storage.write(storageKey, null);
        this.coordinate = estimatedPlace();
        this.isEstimated = true;
        this.isDenied = true;
        this.dispatchEvent(new Event("change"));
      },
      { maximumAge: 3_600_000 },
    );
  }
}

/**
 * A place with roughly the right clock: solar noon near midday, at a middle northern
 * latitude because a time zone does not reveal one.
 */
export function estimatedPlace(now = new Date()) {
  const year = now.getFullYear();
  // Minutes west of Greenwich, which daylight saving time lowers.
  const standardOffset = Math.max(
    new Date(year, 0, 1).getTimezoneOffset(),
    new Date(year, 6, 1).getTimezoneOffset(),
  );
  return { latitude: 35, longitude: -standardOffset / 4 };
}

function isCoordinate(value) {
  return Math.abs(value?.latitude) <= 90 && Math.abs(value?.longitude) <= 180;
}
