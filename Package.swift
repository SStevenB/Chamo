// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Chamo",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure logic: OCR, finding the question, hotkey state machine, prompts, Claude runner.
        .target(name: "ChamoCore", path: "Sources/ChamoCore"),
        // The menu bar app.
        .executableTarget(name: "Chamo", dependencies: ["ChamoCore"], path: "Sources/Chamo"),
        // CLI for testing the finder (+ optionally Claude) on an image file.
        .executableTarget(name: "chamocheck", dependencies: ["ChamoCore"], path: "Sources/chamocheck"),
        // Plain test runner (no Xcode/XCTest needed). Never calls Claude.
        .executableTarget(name: "ChamoTests", dependencies: ["ChamoCore"], path: "Tests/ChamoTests"),
    ]
)
