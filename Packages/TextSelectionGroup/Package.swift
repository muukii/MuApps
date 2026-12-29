// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "TextSelectionGroup",
  platforms: [
    .macOS(.v26), .iOS(.v26)
  ],
  products: [
    .library(name: "TextSelectionGroup", targets: ["TextSelectionGroup"])
  ],
  targets: [
    .target(name: "TextSelectionGroup"),
    .testTarget(name: "TextSelectionGroupTests", dependencies: ["TextSelectionGroup"])
  ],
  swiftLanguageModes: [.v6]
)
