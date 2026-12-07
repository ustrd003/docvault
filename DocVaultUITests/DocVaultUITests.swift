import XCTest
import CoreGraphics
import CoreText

final class DocVaultUITests: XCTestCase {
    @MainActor
    func testDiagnosticLaunchesWithoutRequiringAI() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "--pdf-diagnostic"]
        app.launchEnvironment["DOCVAULT_UI_TEST_LIBRARY"] = UUID().uuidString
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
        let url = try makeSyntheticPDF()
        defer { try? FileManager.default.removeItem(at: url) }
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
    @MainActor
    func testManualApprovalAndSavedReopeningAfterRelaunch() throws {
        continueAfterFailure = false
        let source = try makeSyntheticPDF()
        defer { try? FileManager.default.removeItem(at: source) }
        let before = try Data(contentsOf: source)
        let app = XCUIApplication()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES"]
        app.launchEnvironment["DOCVAULT_UI_TEST_LIBRARY"] = UUID().uuidString
        app.launch()
        app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
        let importButton = app.buttons["importInboxPDF"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 15))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: importButton)
        waitForExpectations(timeout: 10)
        importButton.click()
        app.typeKey("g", modifierFlags: [.command, .shift])
        app.typeKey("a", modifierFlags: .command)
        app.typeText(source.path)
        app.typeKey(.return, modifierFlags: [])
        let open = app.buttons["Open"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.click()
        let status = app.staticTexts["inboxProcessingStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 15))
        let filename = app.textFields["reviewFilename"]
        XCTAssertTrue(filename.waitForExistence(timeout: 5))
        filename.click(); app.typeKey("a", modifierFlags: .command)
        filename.typeText("A descriptive household statement.pdf")
        let title = app.textFields["reviewTitle"]
        title.click(); app.typeKey("a", modifierFlags: .command)
        title.typeText("Fictional household statement")
        app.buttons["approveInboxDocument"].click()
        let snapshot = XCTAttachment(string: app.debugDescription)
        snapshot.lifetime = .keepAlways
        add(snapshot)
        expectation(for: NSPredicate(format: "label == %@ OR value == %@", "Approved", "Approved"), evaluatedWith: status)
        waitForExpectations(timeout: 15)
        app.terminate()
        app.launch(); app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
        let saved = app.staticTexts.matching(NSPredicate(format: "label == %@ OR value == %@", "Fictional household statement", "Fictional household statement")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 15))
        saved.click()
        expectation(for: NSPredicate(format: "label == %@ OR value == %@", "Approved", "Approved"), evaluatedWith: app.staticTexts["inboxProcessingStatus"])
        waitForExpectations(timeout: 10)
        XCTAssertEqual(app.textFields["reviewFilename"].value as? String, "A descriptive household statement.pdf")
        let preview = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        preview.name = "Saved synthetic document"
        preview.lifetime = .keepAlways
        add(preview)
        XCTAssertEqual(try Data(contentsOf: source), before)
        app.terminate()
    }

    private func makeSyntheticPDF() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        context.textPosition = CGPoint(x: 40, y: 700)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 12, nil)
        ]
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: "Fictional energy statement", attributes: attributes)), context)
        context.endPDFPage()
        context.closePDF()
        return url
    }

}
