// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "BBBar",
    platforms: [.macOS(.v13), .iOS(.v17)],
    products: [
        .executable(name: "BBBar", targets: ["BBBar"]),
        // Ядро и общий интерфейс для приложения на iPhone (подключаются из iOS/BBBar.xcodeproj).
        .library(name: "BBBarCore", targets: ["BBBarCore"]),
        .library(name: "BBBarUI", targets: ["BBBarUI"]),
    ],
    targets: [
        // Логика без интерфейса: модели, клиент MoMa, курсы, формула, Keychain, точки, обновление.
        .target(name: "BBBarCore", path: "Sources/BBBarCore"),
        // Общий интерфейс macOS и iOS: цвета, формат чисел, полоса порога, карточка точки.
        .target(name: "BBBarUI", dependencies: ["BBBarCore"], path: "Sources/BBBarUI"),
        // Приложение в строке меню (только интерфейс, только macOS).
        .executableTarget(name: "BBBar", dependencies: ["BBBarCore", "BBBarUI"], path: "Sources/BBBar"),
        // Тесты логики (Swift Testing). Нужен Xcode:
        // DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
        .testTarget(
            name: "BBBarCoreTests",
            dependencies: ["BBBarCore"],
            path: "Tests/BBBarCoreTests",
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "BBBarUITests", dependencies: ["BBBarUI"], path: "Tests/BBBarUITests"),
    ]
)
