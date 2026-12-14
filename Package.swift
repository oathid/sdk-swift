// swift-tools-version: 6.0
//
// The OathID flow SDK for Swift. Apple frameworks only: no package dependencies.
// iOS 16 is the minimum (record 0029, decision D-7). macOS 13 is in the list only
// for the unit tests on the host (`swift test`). macOS is not a supported platform.
import PackageDescription

let package = Package(
  name: "OathID",
  platforms: [
    .iOS(.v16),
    .macOS(.v13),
  ],
  products: [
    .library(name: "OathID", targets: ["OathID"])
  ],
  targets: [
    .target(name: "OathID"),
    .testTarget(name: "OathIDTests", dependencies: ["OathID"]),
  ],
  swiftLanguageModes: [.v6]
)
