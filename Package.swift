// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "PinchPad",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "PinchPad", targets: ["PinchPad"])
    ],
    targets: [
        .target(
            name: "CMultitouch",
            path: "Sources/CMultitouch",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("CoreFoundation")
            ]
        ),
        .executableTarget(
            name: "PinchPad",
            dependencies: ["CMultitouch"],
            path: "Sources/PinchPad",
            linkerSettings: [
                .linkedFramework("Accelerate"),
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("QuartzCore")
            ]
        )
    ]
)
