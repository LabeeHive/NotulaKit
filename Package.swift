// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "NotulaKit",
  defaultLocalization: "en",
  platforms: [
    .macOS("15.4"),
    .iOS("17.0"),
  ],
  products: [
    .library(name: "NotulaKit", targets: ["NotulaKit"]),
    .library(name: "NotulaMarkdownKit", targets: ["NotulaMarkdownKit"]),
    .library(name: "NotulaKitEditor", targets: ["NotulaKitEditor"]),
    .library(name: "NotulaKitUIKit", targets: ["NotulaKitUIKit"]),
    .library(name: "NotulaMathKit", targets: ["NotulaMathKit"]),
  ],
  targets: [
    .target(
      name: "NotulaKit",
      path: "Sources/NotulaKit"
    ),
    .target(
      name: "NotulaMarkdownKit",
      dependencies: ["NotulaKit"],
      path: "Sources/NotulaMarkdownKit"
    ),
    .target(
      name: "NotulaKitEditor",
      dependencies: [
        .target(name: "NotulaKitAppKit", condition: .when(platforms: [.macOS])),
        .target(name: "NotulaKitUIKit", condition: .when(platforms: [.iOS])),
      ]
    ),
    .target(
      name: "NotulaKitAppKit",
      dependencies: ["NotulaKit", "NotulaMarkdownKit"],
      path: "Sources/NotulaKitAppKit",
      resources: [.process("Resources")]
    ),
    .target(
      name: "NotulaKitUIKit",
      dependencies: ["NotulaKit", "NotulaMarkdownKit"],
      path: "Sources/NotulaKitUIKit",
      resources: [.process("Resources")]
    ),
    .executableTarget(
      name: "NotulaPlayground",
      dependencies: ["NotulaKit", "NotulaMarkdownKit", "NotulaKitAppKit", "NotulaMathKit"],
      path: "Sources/NotulaPlayground",
      resources: [.process("Resources")]
    ),
    .executableTarget(
      name: "NotulaBench",
      dependencies: ["NotulaKit", "NotulaMarkdownKit"],
      path: "Sources/NotulaBench"
    ),
    .target(
      name: "NotulaMathKit",
      dependencies: ["NotulaKit"],
      path: "Sources/NotulaMathKit"
    ),
    .testTarget(
      name: "NotulaKitTests",
      dependencies: ["NotulaKit", "NotulaMarkdownKit"],
      path: "Tests/NotulaKitTests"
    ),
    .testTarget(
      name: "NotulaMathKitTests",
      dependencies: ["NotulaMathKit", "NotulaKit"],
      path: "Tests/NotulaMathKitTests"
    ),
    .testTarget(
      name: "NotulaKitEditorTests",
      dependencies: ["NotulaKitEditor", "NotulaKit", "NotulaMarkdownKit"],
      path: "Tests/NotulaKitEditorTests"
    ),
  ]
)
