// swift-tools-version: 6.2
import Foundation
import PackageDescription

// SwiftPM runs the executable outside an .app when launched from Xcode, so
// Bundle.main has no Info.plist. Embed one in the binary; the .app bundle
// built by build.sh still uses its own generated Info.plist.
let embeddedInfoPlist = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .appendingPathComponent("Support/Info.plist")
    .path

let package = Package(
    name: "MyFileManager",
    platforms: [.macOS(.v15)],
    targets: [
        // Rules and data logic with no SwiftUI, so tests run without the app.
        .target(name: "MyFileManagerKit"),
        .executableTarget(
            name: "MyFileManager",
            dependencies: ["MyFileManagerKit"],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", embeddedInfoPlist,
                ])
            ]
        ),
        .testTarget(name: "MyFileManagerKitTests", dependencies: ["MyFileManagerKit"]),
    ]
)
