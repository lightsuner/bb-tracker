import XCTest

/// UI-тесты в тестовом режиме (BBBAR_MOCK=1): без сети, Keychain и настоящих логинов.
final class BBBarPhoneUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment = ["BBBAR_MOCK": "1", "BBBAR_MOCK_COUNT": "3"]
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
        app.launchEnvironment = ["BBBAR_BASE_URL": "http://127.0.0.1:9", "BBBAR_MOCK_COUNT": "1"]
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
