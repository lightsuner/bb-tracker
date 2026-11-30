// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "BBBar",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "BBBar", targets: ["BBBar"]),
    ],
    targets: [
        // Логика без интерфейса: модели, клиент MOMA, курсы, формула, Keychain.
        .target(name: "MomaCore", path: "Sources/MomaCore"),
        // Приложение в строке меню.
        .executableTarget(name: "BBBar", dependencies: ["MomaCore"], path: "Sources/BBBar"),
        // Самопроверки без XCTest (работают и с Command Line Tools): swift run MomaChecks
        .executableTarget(
            name: "MomaChecks",
            dependencies: ["MomaCore"],
            path: "Sources/MomaChecks",
            resources: [.copy("get_dashboard_sales_table.json"), .copy("get_dashboard_active_machines_boxes.json")]
        ),
    ]
)
