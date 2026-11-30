// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "BBBar",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "BBBar", targets: ["BBBar"]),
    ],
    targets: [
        // Логика без интерфейса: модели, клиент MoMa, курсы, формула, Keychain.
        .target(name: "BBBarCore", path: "Sources/BBBarCore"),
        // Приложение в строке меню.
        .executableTarget(name: "BBBar", dependencies: ["BBBarCore"], path: "Sources/BBBar"),
        // Самопроверки без XCTest (работают и с Command Line Tools): swift run BBBarChecks
        .executableTarget(
            name: "BBBarChecks",
            dependencies: ["BBBarCore"],
            path: "Sources/BBBarChecks",
            resources: [.copy("get_dashboard_sales_table.json"), .copy("get_dashboard_active_machines_boxes.json")]
        ),
    ]
)
