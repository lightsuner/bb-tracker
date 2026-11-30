// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "BBBar",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "BBBar", targets: ["BBBar"]),
    ],
    targets: [
        // Логика без интерфейса: модели, клиент MoMa, курсы, формула, Keychain, точки, обновление.
        .target(name: "BBBarCore", path: "Sources/BBBarCore"),
        // Приложение в строке меню (только интерфейс).
        .executableTarget(name: "BBBar", dependencies: ["BBBarCore"], path: "Sources/BBBar"),
        // Тесты логики (Swift Testing). Нужен Xcode:
        // DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
        .testTarget(
            name: "BBBarCoreTests",
            dependencies: ["BBBarCore"],
            path: "Tests/BBBarCoreTests",
            resources: [.copy("Fixtures")]
        ),
    ]
)
