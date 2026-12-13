// swift-tools-version: 6.4
import PackageDescription

let useRemoteDeps = Context.environment["SUDOKU_USE_REMOTE_DEPS"] != nil

let esperluetteDep: Package.Dependency =
    useRemoteDeps
    ? .package(url: "https://github.com/g-cqd/Esperluette.git", branch: "main")
    : .package(name: "Esperluette", path: "../../../family/Esperluette")

let package = Package(
    name: "SudokuSite",
    defaultLocalization: "en",
    platforms: [.macOS("15.6")],
    dependencies: [
        esperluetteDep
    ],
    targets: [
        .executableTarget(
            name: "SudokuSite",
            dependencies: [
                .product(name: "Esperluette", package: "Esperluette"),
                .product(name: "Ampersand", package: "Esperluette")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InferIsolatedConformances"),
                .enableUpcomingFeature("InternalImportsByDefault"),
                .enableUpcomingFeature("MemberImportVisibility")
            ]
        )
    ]
)
