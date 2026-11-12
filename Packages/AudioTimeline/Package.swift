// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
  name: "swift-audio-timeline",
  platforms: [
    .iOS(.v17),
    .macOS(.v14),
  ],
  products: [
    .library(name: "AudioTimeline", targets: ["AudioTimeline"]),
  ],
  targets: [
    .target(name: "AudioTimeline"),
    .testTarget(name: "AudioTimelineTests", dependencies: ["AudioTimeline"]),
  ],
  swiftLanguageModes: [.v6]
)
