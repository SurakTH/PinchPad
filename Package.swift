// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "LaunchGrid",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "LaunchGrid", targets: ["LaunchGrid"])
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
            name: "LaunchGrid",
            dependencies: ["CMultitouch"],
            path: "Sources/LaunchGrid",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        )
    ]
)
