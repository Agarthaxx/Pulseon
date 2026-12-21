// swift-tools-version: 6.0
import PackageDescription

// Pulseon, app macOS seulement. Le cœur est volontairement sans dépendance
// sur SwiftUI ni SwiftData : la logique d'agrégation est du Swift pur, donc
// testable en ligne de commande.
let package = Package(
    name: "PulseonCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "PulseonCore", targets: ["PulseonCore"]),
        .library(name: "PulseonUI", targets: ["PulseonUI"]),
        .executable(name: "PulseonMac", targets: ["PulseonMac"]),
    ],
    targets: [
        .target(name: "PulseonCore"),
        // Les vues, sans AppKit : elles se rendent hors écran (preview, tests)
        // sans fenêtre ni application, et tout ce qui touche au système leur
        // arrive déjà traduit par PulseonMacKit.
        .target(name: "PulseonUI", dependencies: ["PulseonCore"]),
        // Tout le code macOS sauf le point d'entrée. Une bibliothèque, et pas
        // l'exécutable, parce qu'un `@main` démarre l'app dans le processus de
        // test : la cible exécutable est donc réduite au strict minimum, et
        // tout ce qui mérite d'être testé vit ici.
        .target(name: "PulseonMacKit", dependencies: ["PulseonCore", "PulseonUI"]),
        .executableTarget(name: "PulseonMac", dependencies: ["PulseonMacKit", "PulseonUI"]),
        .testTarget(name: "PulseonCoreTests", dependencies: ["PulseonCore"]),
        .testTarget(name: "PulseonUITests", dependencies: ["PulseonUI"]),
        .testTarget(name: "PulseonMacKitTests", dependencies: ["PulseonMacKit"]),
    ]
)
