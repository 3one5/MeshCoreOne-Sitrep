// swift-tools-version: 6.0
import PackageDescription

// TAK server for iTAK / ATAK / WinTAK, adapted from Meshtastic-Apple (GPL-3.0).
// Built in Swift 5 language mode, as the code it was adapted from is; the app talks to it
// only through the small public API in TAKServer.swift.
let package = Package(
  name: "MC1TAK",
  platforms: [.iOS(.v18), .macOS(.v15)],
  products: [
    .library(name: "MC1TAK", targets: ["MC1TAK"])
  ],
  targets: [
    .target(name: "MC1TAK"),
    .testTarget(name: "MC1TAKTests", dependencies: ["MC1TAK"]),
  ],
  swiftLanguageModes: [.v5]
)
