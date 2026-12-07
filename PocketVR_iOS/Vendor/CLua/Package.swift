// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CLua",
    platforms: [.iOS(.v15)],
    products: [
        .library(name: "CLua", targets: ["CLua"])
    ],
    targets: [
        .target(
            name: "CLua",
            path: "Sources/CLua",
            exclude: [],
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("include"),
                .headerSearchPath("src"),
                .define("LUA_USE_C89"),
                .define("LUA_COMPAT_5_3")
            ]
        )
    ]
)
