// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Talkless",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Talkless", targets: ["Talkless"])
    ],
    targets: [
        .executableTarget(
            name: "Talkless",
            path: "Sources/Talkless",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreML"),
                .linkedFramework("Speech"),
                .linkedFramework("ApplicationServices")
            ]
        )
    ]
)
