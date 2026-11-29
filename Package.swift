// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Talkless",
    platforms: [
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .library(name: "TalklessCore", targets: ["TalklessCore"]),
        .executable(name: "Talkless", targets: ["Talkless"])
    ],
    targets: [
        // Núcleo 100% multiplataforma (macOS 14+ e iOS 17+): modelos, Parakeet CoreML, Apple Speech, IA y persistencia
        .target(
            name: "TalklessCore",
            path: "Sources/TalklessCore",
            linkerSettings: [
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreML"),
                .linkedFramework("Speech")
            ]
        ),
        // App nativa de macOS (AppKit, barra de menú, atajos globales, pegado ⌘V, Modo Reuniones)
        .executableTarget(
            name: "Talkless",
            dependencies: ["TalklessCore"],
            path: "Sources/Talkless",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreML"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("Speech"),
                .linkedFramework("ApplicationServices")
            ]
        )
    ]
)
