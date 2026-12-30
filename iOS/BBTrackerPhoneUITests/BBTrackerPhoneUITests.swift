import XCTest

/// UI-тесты в тестовом режиме (BBTRACKER_MOCK=1): без сети, Keychain и настоящих логинов.
/// Язык — русский (BBTRACKER_LANGUAGE), чтобы тексты не зависели от языка симулятора.
final class BBTrackerPhoneUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment = ["BBTRACKER_MOCK": "1", "BBTRACKER_MOCK_COUNT": "3", "BBTRACKER_LANGUAGE": "ru"]
        app.launch()
    }

    func testSummaryShowsAllPoints() {
        XCTAssertTrue(app.staticTexts["totalShare"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "pointCard").count, 3)
        XCTAssertTrue(app.staticTexts["Тестовая точка 3"].exists)
        XCTAssertNotEqual(app.staticTexts["totalShare"].label, "—")
    }

    func testOpenPointShowsPeriods() {
        app.buttons.matching(identifier: "pointCard").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Этот месяц"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Прошлый месяц"].exists)
    }

    /// Язык переключается сразу, а открытые настройки не закрываются.
    func testSwitchLanguageInSettings() {
        app.terminate()
        app.launchEnvironment = ["BBTRACKER_MOCK": "1", "BBTRACKER_MOCK_COUNT": "3"]   // без BBTRACKER_LANGUAGE: выбор из настроек
        app.launch()
        app.buttons["settingsButton"].tap()
        let picker = app.buttons["languagePicker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))

        picker.tap()
        app.buttons["English"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))      // лист настроек остался открыт
        XCTAssertTrue(app.staticTexts["Coffee points"].exists || app.staticTexts["COFFEE POINTS"].exists)

        picker.tap()
        app.buttons["Русский"].tap()
        XCTAssertTrue(app.buttons["Готово"].waitForExistence(timeout: 5))
        app.buttons["doneButton"].tap()
        XCTAssertTrue(app.buttons["settingsButton"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["settingsButton"].label, "Настройки")

        // Вернуть «как в системе», чтобы не влиять на другие запуски.
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "System", "Как в системе")).firstMatch.tap()
    }

    func testAddAndDeletePoint() {
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.buttons["addPoint"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "pointRow").count, 3)

        app.buttons["addPoint"].tap()
        let name = app.textFields["nameField"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("Новая точка")
        let user = app.textFields["usernameField"]
        user.tap(); user.typeText("newuser")
        let pass = app.secureTextFields["passwordField"]
        pass.tap(); pass.typeText("secret")
        let share = app.textFields["shareField"]
        // Поле справа от подписи: нажимаем в правую часть строки.
        share.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        share.typeText("5")
        XCTAssertTrue(app.buttons["saveButton"].isEnabled)
        app.buttons["saveButton"].tap()

        XCTAssertTrue(app.staticTexts["Новая точка"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "pointRow").count, 4)

        // Удаление: свайп и подтверждение.
        app.buttons.matching(identifier: "pointRow").element(boundBy: 3).swipeLeft()
        // Кнопка свайпа: «Delete» или «Удалить» — зависит от языка симулятора.
        let swipeDelete = app.buttons.matching(NSPredicate(format: "label IN %@ OR identifier IN %@", ["Delete", "Удалить"], ["Delete", "Удалить"])).firstMatch
        XCTAssertTrue(swipeDelete.waitForExistence(timeout: 5))
        swipeDelete.tap()
        let confirm = app.buttons["Удалить вместе с паролем"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertFalse(app.staticTexts["Новая точка"].waitForExistence(timeout: 2))
        XCTAssertEqual(app.buttons.matching(identifier: "pointRow").count, 3)

        app.buttons["doneButton"].tap()
        XCTAssertEqual(app.buttons.matching(identifier: "pointCard").count, 3)
    }

    func testSaveDisabledUntilFormComplete() {
        app.buttons["settingsButton"].tap()
        app.buttons["addPoint"].tap()
        XCTAssertTrue(app.buttons["saveButton"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["saveButton"].isEnabled)
    }

    /// Сервер недоступен (закрытый порт): на карточке понятная ошибка, на экране точки — «Подробнее».
    func testReadableErrorWhenServerUnreachable() {
        app.terminate()
        app.launchEnvironment = ["BBTRACKER_BASE_URL": "http://127.0.0.1:9", "BBTRACKER_MOCK_COUNT": "1", "BBTRACKER_LANGUAGE": "ru"]
        app.launch()
        let error = app.staticTexts.matching(identifier: "errorMessage").firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 20))
        XCTAssertFalse(error.label.contains("URLError"))
        XCTAssertFalse(error.label.contains("HTTP"))
        attach("5-error-card")
        app.buttons.matching(identifier: "pointCard").firstMatch.tap()
        XCTAssertTrue(app.buttons["Подробнее"].waitForExistence(timeout: 5) || app.staticTexts["Подробнее"].exists)
        attach("6-error-point")
    }

    /// График аналитики: ведение пальцем не прокручивает экран и не уводит «назад», прокрутка и нажатие работают.
    func testChartScrubbing() {
        app.terminate()
        app.launchEnvironment["BBTRACKER_ANALYTICS_PERIOD"] = "last30Days"
        app.launch()
        app.buttons["analyticsButton"].tap()
        let chart = app.descendants(matching: .any).matching(identifier: "chartScrubber").firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: 5))
        let period = app.buttons["analyticsPeriod"]
        let top = period.frame.minY
        func at(_ x: Double, _ y: Double = 0.5) -> XCUICoordinate { chart.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }

        // Вправо и влево, сразу и после удержания: экран на месте, «назад» не сработало.
        at(0.3).press(forDuration: 0.01, thenDragTo: at(0.9), withVelocity: 100, thenHoldForDuration: 0.1)
        at(0.9).press(forDuration: 0.01, thenDragTo: at(0.3))
        at(0.3).press(forDuration: 0.5, thenDragTo: at(0.8, 0.1))
        XCTAssertTrue(chart.exists)
        XCTAssertEqual(period.frame.minY, top, accuracy: 1)

        // Нажатие закрепляет подсказку.
        at(0.5).tap()
        attach("7-chart-tooltip")

        // Вверх по графику — обычная прокрутка.
        at(0.5, 0.9).press(forDuration: 0.01, thenDragTo: at(0.5, -0.6))
        XCTAssertLessThan(period.frame.minY, top - 50)
    }

    /// Снимки экранов для глазной проверки: прикладываются к результатам тестов.
    func testScreenshots() {
        XCTAssertTrue(app.staticTexts["totalShare"].waitForExistence(timeout: 5))
        attach("1-summary")
        app.buttons.matching(identifier: "pointCard").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Этот месяц"].waitForExistence(timeout: 5))
        attach("2-point")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.buttons["addPoint"].waitForExistence(timeout: 5))
        attach("3-settings")
        app.buttons["addPoint"].tap()
        XCTAssertTrue(app.textFields["nameField"].waitForExistence(timeout: 5))
        attach("4-new-point")
    }

    private func attach(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
