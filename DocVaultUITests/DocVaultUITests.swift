import XCTest
import CoreGraphics
import CoreText

final class DocVaultUITests: XCTestCase {
    @MainActor
    func testDiagnosticLaunchesWithoutRequiringAI() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 5) {
            app.typeKey("n", modifierFlags: .command)
        }
        XCTAssertTrue(app.staticTexts["modelStatus"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["runSyntheticTest"].exists)
        XCTAssertTrue(app.buttons["Refresh Availability"].exists)
        XCTAssertTrue(app.buttons["choosePDF"].exists)
        app.buttons["choosePDF"].click()
        XCTAssertTrue(app.dialogs.firstMatch.waitForExistence(timeout: 5) || app.sheets.firstMatch.exists)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(app.buttons["runSyntheticTest"].exists)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try! XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        context.textPosition = CGPoint(x: 40, y: 700)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 12, nil)
        ]
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: "Fictional energy statement", attributes: attributes)), context)
        context.endPDFPage()
        context.closePDF()
        app.buttons["choosePDF"].click()
        app.typeKey("g", modifierFlags: [.command, .shift])
        app.typeKey("a", modifierFlags: .command)
        app.typeText(url.path)
        app.typeKey(.return, modifierFlags: [])
        let open = app.buttons["Open"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.click()
        let status = app.descendants(matching: .any)["pdfExtractionStatus"].firstMatch
        let snapshot = XCTAttachment(string: app.debugDescription)
        snapshot.lifetime = .keepAlways
        add(snapshot)
        let extracted = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "1 page(s)", "1 page(s)")
        expectation(for: extracted, evaluatedWith: status)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(app.buttons["analyzePDF"].exists)
        app.terminate()
    }
}
