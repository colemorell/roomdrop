// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RoomDropLiveActivityKit",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "RoomDropLiveActivityKit", targets: ["RoomDropLiveActivityKit"])
    ],
    targets: [
        .target(
            name: "RoomDropLiveActivityKit",
            path: "Sources/RoomDropLiveActivityKit"
        )
    ]
)
