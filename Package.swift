// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Inset",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "InsetCore", targets: ["InsetCore"]),
    ],
    targets: [
        // Tiny C shim around forkpty(3) / ioctl(2). Everything that must happen
        // between fork() and exec() lives here, where it is async-signal-safe.
        .target(
            name: "CPTY",
            path: "Sources/CPTY",
            linkerSettings: [.linkedLibrary("util", .when(platforms: [.linux]))]
        ),
        // Platform-independent engine: VT/xterm emulator, PTY process, key encoding,
        // address resolution, search assistance, configuration, shortcut model and
        // the ambient-background math. Foundation only, so it is tested on Linux too.
        .target(
            name: "InsetCore",
            dependencies: ["CPTY"],
            path: "Sources/InsetCore"
        ),
        .testTarget(
            name: "InsetCoreTests",
            dependencies: ["InsetCore"],
            path: "Tests/InsetCoreTests"
        ),
    ]
)

#if os(macOS)
// The macOS app: AppKit panels, SwiftUI interface, WebKit browser, Metal background.
package.products.append(.executable(name: "Inset", targets: ["Inset"]))
package.targets.append(
    .executableTarget(
        name: "Inset",
        dependencies: ["InsetCore"],
        path: "Sources/Inset",
        linkerSettings: [
            .linkedFramework("AppKit"),
            .linkedFramework("WebKit"),
            .linkedFramework("Carbon"),
            .linkedFramework("Metal"),
            .linkedFramework("MetalKit"),
            .linkedFramework("ServiceManagement"),
            .linkedFramework("IOKit"),
            .linkedFramework("AVFoundation"),
            .linkedFramework("CoreMedia"),
        ]
    )
)
#endif
