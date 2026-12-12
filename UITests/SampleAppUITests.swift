import XCTest

// Taps through the sample app like a person would, and saves a screenshot
// at each step. The screenshots end up in the "ios-results" download.

final class SampleAppUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testTapThroughTheApp() throws {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.staticTexts["title"].waitForExistence(timeout: 15))
        snap(app, "1-launch")

        let button = app.buttons["tapButton"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        button.tap()
        button.tap()
        XCTAssertEqual(app.staticTexts["countLabel"].label, "Taps: 3")
        snap(app, "2-after-taps")

        let field = app.textFields["nameField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Tester")
        snap(app, "3-typed-name")

        app.buttons["detailsLink"].tap()
        let greeting = app.staticTexts["greeting"]
        XCTAssertTrue(greeting.waitForExistence(timeout: 5))
        XCTAssertEqual(greeting.label, "Hi Tester!")
        XCTAssertEqual(app.staticTexts["summary"].label, "You tapped 3 times.")
        snap(app, "4-details")
    }

    @MainActor
    private func snap(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
