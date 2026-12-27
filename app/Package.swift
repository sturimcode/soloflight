// swift-tools-version: 6.2
import PackageDescription

// The speech library is read from a local copy, so building never touches the internet. FLUIDAUDIO points somewhere else if needed.
let home = Context.environment["HOME"] ?? ""
let speech = Context.environment["FLUIDAUDIO"] ?? "\(home)/.cache/soloflight/src/fluidaudio-0.18.8"
let speechName = speech.split(separator: "/").last.map(String.init) ?? "FluidAudio"

let package = Package(
    name: "Soloflight",
    platforms: [.macOS("26.0")],
    products: [.executable(name: "Soloflight", targets: ["App"]), .executable(name: "Fetch", targets: ["Fetch"]), .executable(name: "check", targets: ["Check"])],
    dependencies: [.package(path: speech, traits: [])],
    targets: [
        .target(name: "Core"),
        .systemLibrary(name: "CLlama", pkgConfig: "llama"),
        .systemLibrary(name: "CGgml", pkgConfig: "ggml"),
        .systemLibrary(name: "CSandbox"),
        .target(name: "Picker", dependencies: ["Core", "CLlama", "CGgml"]),
        .target(name: "Ears", dependencies: ["Core", .product(name: "FluidAudio", package: speechName)]),
        .target(name: "Eyes", dependencies: ["Core"]),
        .target(name: "Hands", dependencies: ["Core", "Eyes"]),
        .target(name: "Session", dependencies: ["Core", "Picker", "Ears", "Eyes", "Hands", "CSandbox"]),
        .target(name: "Stage", dependencies: ["Core"]),
        .target(name: "Supply"),
        .executableTarget(name: "Fetch", dependencies: ["Supply", "CSandbox"]),
        .executableTarget(name: "App", dependencies: ["Core", "Session", "Eyes", "Hands", "Stage", "Supply"]),
        .executableTarget(name: "Check", dependencies: ["Core", "Eyes", "Hands", "Picker", "Ears", "Session", "Stage"]),
        .testTarget(name: "AppTests", dependencies: ["App"]),
        .testTarget(name: "CoreTests", dependencies: ["Core"]),
        .testTarget(name: "EarsTests", dependencies: ["Core", "Ears", .product(name: "FluidAudio", package: speechName)]),
        .testTarget(name: "EyesTests", dependencies: ["Eyes"]),
        .testTarget(name: "HandsTests", dependencies: ["Hands"]),
        .testTarget(name: "PickerTests", dependencies: ["Picker"]),
        .testTarget(name: "SessionTests", dependencies: ["Picker", "Session"]),
        .testTarget(name: "StageTests", dependencies: ["Stage"]),
        .testTarget(name: "SupplyTests", dependencies: ["Supply", "Fetch"]),
    ]
)
