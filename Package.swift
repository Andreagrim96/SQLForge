// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SQLForge",
    defaultLocalization: "it",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "SQLForge", targets: ["SQLForge"]),
    ],
    targets: [
        // Contenuti del corso, motore SQLite isolato, correzione e progressi. Nessuna interfaccia.
        .target(
            name: "SQLForgeCore",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        // Interfaccia SwiftUI/AppKit, stampa e collaudo dell'interfaccia.
        .target(
            name: "SQLForgeUI",
            dependencies: ["SQLForgeCore"]
        ),
        // Punto d'ingresso dell'app.
        .executableTarget(
            name: "SQLForge",
            dependencies: ["SQLForgeUI"]
        ),
        // Usa la vera app dall'interno e ne fotografa le schermate. Non entra nel DMG.
        .executableTarget(
            name: "CollaudoInterfaccia",
            dependencies: ["SQLForgeUI", "SQLForgeCore"],
            path: "Tests/CollaudoInterfaccia"),
        .testTarget(
            name: "SQLForgeCoreTests",
            dependencies: ["SQLForgeCore"]
        ),
        .testTarget(
            name: "SQLForgeUITests",
            dependencies: ["SQLForgeUI"]
        ),
    ]
)
