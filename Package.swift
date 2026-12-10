// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "UnicodeCollation",
    platforms: [
        .macOS(.v13),
        .iOS(.v16),
    ],
    products: [
        .library(name: "UnicodeCollation", targets: ["UnicodeCollation"]),
    ],
    dependencies: [
        .package(url: "https://github.com/BITS-Freeware/swift-unicode-normalization.git", exact: "0.1.1"),
    ],
    targets: [
        .target(
            name: "UnicodeCollation",
            dependencies: [
                .product(name: "UnicodeNormalization", package: "swift-unicode-normalization"),
            ]
        ),
        .testTarget(
            name: "UnicodeCollationTests",
            dependencies: ["UnicodeCollation"]
        ),
    ]
)