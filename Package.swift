// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "BBTracker",
    platforms: [.macOS(.v13), .iOS(.v17)],
    products: [
        .executable(name: "BBTracker", targets: ["BBTracker"]),
        // Ядро и общий интерфейс для приложения на iPhone (подключаются из iOS/BBTracker.xcodeproj).
        .library(name: "BBTrackerCore", targets: ["BBTrackerCore"]),
        .library(name: "BBTrackerUI", targets: ["BBTrackerUI"]),
    ],
    targets: [
        // Логика без интерфейса: модели, клиент MoMa, курсы, формула, Keychain, точки, обновление.
        .target(name: "BBTrackerCore", path: "Sources/BBTrackerCore"),
        // Общий интерфейс macOS и iOS: цвета, формат чисел, полоса порога, карточка точки.
        .target(name: "BBTrackerUI", dependencies: ["BBTrackerCore"], path: "Sources/BBTrackerUI"),
        // Приложение в строке меню (только интерфейс, только macOS).
        .executableTarget(name: "BBTracker", dependencies: ["BBTrackerCore", "BBTrackerUI"], path: "Sources/BBTracker"),
        // Тесты логики (Swift Testing). Нужен Xcode:
        // DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
        .testTarget(
            name: "BBTrackerCoreTests",
            dependencies: ["BBTrackerCore"],
            path: "Tests/BBTrackerCoreTests",
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "BBTrackerUITests", dependencies: ["BBTrackerUI"], path: "Tests/BBTrackerUITests"),
    ]
)
