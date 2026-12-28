// swift-tools-version: 5.10
// SPDX-License-Identifier: MIT
import PackageDescription

let package = Package(
  name: "DeskflowWindows", platforms: [.macOS("15.0")],
  targets: [
    .target(name: "DeskflowWindows", path: "Sources"),
    .testTarget(name: "ShareTests", dependencies: ["DeskflowWindows"], path: "Tests"),
  ])
