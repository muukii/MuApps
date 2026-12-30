// Writes what the app calculates at fixed moments, as the reference of the web app.

import Foundation
import simd

struct Moment {
  let name: String
  let date: String
  let place: GeographicCoordinate
  let zone: String
}

let tokyo = GeographicCoordinate(latitude: 35.7, longitude: 139.7)
let moments = [
  Moment(name: "dawn", date: "2026-12-27T06:20:00+09:00", place: tokyo, zone: "Asia/Tokyo"),
  Moment(name: "sunrise", date: "2027-04-02T05:35:00+09:00", place: tokyo, zone: "Asia/Tokyo"),
  Moment(name: "noon", date: "2026-12-27T11:44:00+09:00", place: tokyo, zone: "Asia/Tokyo"),
  Moment(name: "sunset", date: "2026-12-27T16:36:00+09:00", place: tokyo, zone: "Asia/Tokyo"),
  Moment(name: "dusk", date: "2026-12-27T17:10:00+09:00", place: tokyo, zone: "Asia/Tokyo"),
  Moment(name: "moonless", date: "2026-12-27T19:00:00+09:00", place: tokyo, zone: "Asia/Tokyo"),
  Moment(name: "half moon", date: "2026-12-31T04:00:00+09:00", place: tokyo, zone: "Asia/Tokyo"),
  Moment(name: "full moon", date: "2027-01-22T22:00:00+09:00", place: tokyo, zone: "Asia/Tokyo"),
  Moment(name: "moonrise", date: "2027-01-22T17:20:00+09:00", place: tokyo, zone: "Asia/Tokyo"),
  Moment(
    name: "a minute after midnight", date: "2026-12-27T00:01:00+09:00", place: tokyo,
    zone: "Asia/Tokyo"),
  Moment(
    name: "Sydney", date: "2026-12-27T19:30:00+11:00",
    place: .init(latitude: -33.9, longitude: 151.2), zone: "Australia/Sydney"),
  // The clocks go back on this day, so it has 25 hours.
  Moment(
    name: "Helsinki", date: "2026-10-25T23:59:00+02:00",
    place: .init(latitude: 60.2, longitude: 24.9), zone: "Europe/Helsinki"),
]

func list(_ vector: SIMD3<Double>) -> [Double] { [vector.x, vector.y, vector.z] }
func list(_ vector: SIMD3<Float>) -> [Float] { [vector.x, vector.y, vector.z] }

/// Coarse pictures: every pixel is still calculated like one of the full size.
func picture(
  of moment: Moment, size: CGSize, hasLitSides: Bool, isCapsule: Bool, motionTime: Float
) throws -> [String: Any] {
  let date = try Date(moment.date, strategy: .iso8601)
  let light = SkyComposition(
    sky: SkyEphemeris(date: date, coordinate: moment.place), coordinate: moment.place, size: size)
  let pattern = SkyPattern(date: date, timeZone: TimeZone(identifier: moment.zone)!)
  let scale = 0.05
  let width = Int((size.width * scale).rounded())
  let height = Int((size.height * scale).rounded())
  var pixels = [UInt8](repeating: 0, count: width * height * 3)
  ReferenceRender(
    &pixels, width, height, Float(scale), hasLitSides, isCapsule,
    Float(SkyComposition.initialMotionTime) + motionTime, Float(pattern.day),
    SIMD4(pattern.bends, pattern.strength),
    SIMD4(lowHalf: light.sunDirection, highHalf: SIMD2(light.sunFill, light.sunHeight)),
    SIMD4(lowHalf: light.moonDirection, highHalf: SIMD2(light.moonFill, light.moonFullness)),
    light.moonPresence, light.borderSpread,
    light.palette.stops.flatMap { [Float($0.x), Float($0.y), Float($0.z)] })
  return [
    "moment": moment.name,
    "form": hasLitSides ? "sides" : "edge",
    "frame": isCapsule ? "capsule" : "fullScreen",
    "size": ["width": size.width, "height": size.height],
    "scale": scale,
    "motionTime": motionTime,
    "pixels": Data(pixels).base64EncodedString(),
  ]
}

let phone = CGSize(width: 400, height: 860)
let desktop = CGSize(width: 1_440, height: 900)

let skies: [[String: Any]] = try moments.map { moment in
  let date = try Date(moment.date, strategy: .iso8601)
  let sky = SkyEphemeris(date: date, coordinate: moment.place)
  let light = SkyComposition(sky: sky, coordinate: moment.place, size: phone)
  let pattern = SkyPattern(date: date, timeZone: TimeZone(identifier: moment.zone)!)
  return [
    "name": moment.name,
    "time": date.timeIntervalSince1970 * 1_000,
    "zone": moment.zone,
    "place": ["latitude": moment.place.latitude, "longitude": moment.place.longitude],
    "sun": [sky.sun.altitude, sky.sun.azimuth],
    "moon": [sky.moon.altitude, sky.moon.azimuth],
    "moonAppearance": [
      sky.moonAppearance.illuminatedFraction, sky.moonAppearance.phaseAngle,
      sky.moonAppearance.brightLimbAngle,
    ],
    "sunLight": [light.sunDirection.x, light.sunDirection.y, light.sunFill, light.sunHeight],
    "moonLight": [
      light.moonDirection.x, light.moonDirection.y, light.moonFill, light.moonFullness,
    ],
    "moonPresence": light.moonPresence,
    "borderSpread": light.borderSpread,
    "palette": light.palette.stops.map(list),
    "pattern": [
      "day": pattern.day, "strength": pattern.strength, "bends": list(pattern.bends),
    ] as [String: Any],
  ]
}

var pictures: [[String: Any]] = []
for moment in moments {
  for hasLitSides in [false, true] {
    pictures.append(
      try picture(
        of: moment, size: phone, hasLitSides: hasLitSides, isCapsule: false, motionTime: 0))
  }
}
for moment in moments where ["sunset", "half moon"].contains(moment.name) {
  for hasLitSides in [false, true] {
    pictures.append(
      try picture(
        of: moment, size: phone, hasLitSides: hasLitSides, isCapsule: true, motionTime: 0))
    pictures.append(
      try picture(
        of: moment, size: desktop, hasLitSides: hasLitSides, isCapsule: false, motionTime: 9_000))
  }
}

let present = try Date("2026-12-27T12:00:00+09:00", strategy: .iso8601)
let path = SkyPath(present: present, coordinate: tokyo)
let shifts: [Double] = [-86_400, -40_000, -1, 0, 3_600, 16_600, 50_000, 86_400]

var follower = SpringFollower(value: 1)
follower.follow(3, at: present)
let follows = [0, 0.05, 0.15, 0.3, 0.6, 1, 2, 5]

let reference: [String: Any] = [
  "skies": skies,
  "path": [
    "present": present.timeIntervalSince1970 * 1_000,
    "place": ["latitude": tokyo.latitude, "longitude": tokyo.longitude],
    "steps": shifts.map { [$0, path.distance(at: $0)] },
  ] as [String: Any],
  "spring": follows.map { [$0, follower.value(at: present.addingTimeInterval($0))] },
  "pictures": pictures,
]
FileHandle.standardOutput.write(
  try JSONSerialization.data(withJSONObject: reference, options: [.sortedKeys, .prettyPrinted]))
