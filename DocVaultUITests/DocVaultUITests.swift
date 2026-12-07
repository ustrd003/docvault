import XCTest

final class DocVaultUITests: XCTestCase {
    @MainActor
    func testDiagnosticLaunchesWithoutRequiringAI() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["modelStatus"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["runSyntheticTest"].exists)
        XCTAssertTrue(app.buttons["Refresh Availability"].exists)
        app.terminate()
    }
}
