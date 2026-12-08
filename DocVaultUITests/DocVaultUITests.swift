import XCTest
import AppKit
import CoreGraphics
import CoreText
import PDFKit

final class DocVaultUITests: XCTestCase {
    @MainActor
    func testAIConfigurationEditingPersistenceAndDefaults() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "--demonstration", "--ui-reset-preferences"]
        app.launchEnvironment["DOCVAULT_UI_TEST_LIBRARY"] = UUID().uuidString
        app.launch(); app.activate()
        XCTAssertTrue(app.staticTexts["Northstar Energy electricity statement November 2026.pdf"].firstMatch.waitForExistence(timeout: 30))
        app.typeKey(",", modifierFlags: .command)
        app.staticTexts["AI Configuration"].firstMatch.click()
        let editor = app.textViews["aiInstructionEditor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        XCTAssertTrue((editor.value as? String ?? "").contains("FILENAME QUALITY"))
        let settings = app.windows.containing(.textView, identifier: "aiInstructionEditor").firstMatch
        snapshot(app, "AI-01-factory-filename-light", window: settings)
        editor.click(); app.typeKey("a", modifierFlags: .command)
        editor.typeText("Use concise source-supported sentence-case PDF filenames. No mandatory template.")
        XCTAssertTrue(app.staticTexts["aiUnsaved"].exists)
        snapshot(app, "AI-02-custom-unsaved", window: settings)
        app.typeKey("s", modifierFlags: .command)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "value CONTAINS 'Saved. Applies'")).firstMatch.waitForExistence(timeout: 30))
        snapshot(app, "AI-03-custom-saved", window: settings)
        let savedText = editor.value as? String
        editor.click(); app.typeKey("a", modifierFlags: .command); editor.typeText("Discard this fictional draft")
        app.buttons["aiRevert"].click()
        expectation(for: NSPredicate(format: "value == %@", savedText ?? ""), evaluatedWith: editor)
        waitForExpectations(timeout: 10)
        XCTAssertEqual(editor.value as? String, savedText)
        let capability = app.popUpButtons["aiCapability"]
        capability.click(); app.menuItems["Document Summaries"].click()
        XCTAssertTrue((editor.value as? String ?? "").count > 0)
        snapshot(app, "AI-04-summary-editor", window: settings)
        editor.click(); app.typeKey("a", modifierFlags: .command)
        pasteText(String(repeating: "instruction ", count: 1500), into: app)
        app.buttons["aiSave"].click()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "value CONTAINS 'Instructions are too long'")).firstMatch.waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["aiUnsaved"].exists)
        snapshot(app, "AI-05-validation-error", window: settings)
        app.buttons["aiRevert"].click()
        app.buttons["aiRestoreAll"].click()
        snapshot(app, "AI-06-restore-confirmation", window: settings)
        app.buttons["Restore All Defaults"].click()
        XCTAssertTrue(app.staticTexts["aiUnsaved"].exists)
        app.buttons["aiSave"].click()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "value CONTAINS 'Saved. Applies'")).firstMatch.waitForExistence(timeout: 30))
        app.staticTexts["Appearance"].firstMatch.click(); app.radioButtons["Dark"].click()
        app.staticTexts["AI Configuration"].firstMatch.click()
        expectation(for: NSPredicate(format: "value CONTAINS 'FILENAME QUALITY'"), evaluatedWith: editor)
        waitForExpectations(timeout: 10)
        snapshot(app, "AI-07-factory-dark", window: settings)
        app.terminate(); app.launch(); app.activate(); app.typeKey(",", modifierFlags: .command)
        app.staticTexts["AI Configuration"].firstMatch.click()
        XCTAssertTrue(app.textViews["aiInstructionEditor"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["aiUnsaved"].exists)
        XCTAssertTrue((app.textViews["aiInstructionEditor"].value as? String ?? "").contains("FILENAME QUALITY"))
    }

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
        XCTAssertTrue(open.waitForExistence(timeout: 15))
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
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "--ui-reset-preferences", "--ui-ai-unavailable"]
        app.launchEnvironment["DOCVAULT_UI_TEST_LIBRARY"] = UUID().uuidString
        app.launch()
        app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
        let importButton = app.buttons["importInboxPDF"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 15))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: importButton)
        waitForExpectations(timeout: 10)
        importButton.click()
        XCTAssertTrue(app.sheets.firstMatch.waitForExistence(timeout: 10) || app.dialogs.firstMatch.exists)
        app.typeKey("g", modifierFlags: [.command, .shift])
        app.typeKey("a", modifierFlags: .command)
        app.typeText(source.path)
        app.typeKey(.return, modifierFlags: [])
        let open = app.buttons["Open"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 15))
        open.click()
        let status = app.staticTexts["inboxProcessingStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 15))
        app.descendants(matching: .any)["analyzeDocumentMenu"].firstMatch.click()
        app.menuItems["Quick Analysis"].click()
        expectation(for: NSPredicate(format: "label == %@ OR value == %@", "Awaiting review", "Awaiting review"), evaluatedWith: status)
        waitForExpectations(timeout: 30)
        let filename = app.textFields["reviewFilename"]
        XCTAssertTrue(filename.waitForExistence(timeout: 5))
        filename.click(); app.typeKey("a", modifierFlags: .command)
        filename.typeText("A descriptive household statement.pdf")
        app.buttons["newNotebookDuringReview"].click()
        XCTAssertTrue(app.textFields["notebookNameEntry"].waitForExistence(timeout: 5))
        app.textFields["notebookNameEntry"].typeText("Fictional manual filing")
        app.typeKey(.return, modifierFlags: [])
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.textFields["notebookNameEntry"])
        waitForExpectations(timeout: 10)
        XCTAssertEqual(app.popUpButtons["reviewNotebook"].value as? String, "Fictional manual filing")
        app.buttons["section-Additional Metadata"].click()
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
        let saved = app.staticTexts.matching(NSPredicate(format: "label == %@ OR value == %@", "A descriptive household statement.pdf", "A descriptive household statement.pdf")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 15))
        saved.click()
        expectation(for: NSPredicate(format: "label == %@ OR value == %@", "Approved", "Approved"), evaluatedWith: app.staticTexts["inboxProcessingStatus"])
        waitForExpectations(timeout: 10)
        XCTAssertTrue(app.staticTexts["savedFilename"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["savedFilename"].value as? String, "A descriptive household statement.pdf")
        let preview = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        preview.name = "Saved synthetic document"
        preview.lifetime = .keepAlways
        add(preview)
        XCTAssertEqual(try Data(contentsOf: source), before)
        app.terminate()
    }

    @MainActor
    func testOCRModesAndRerunPreserveManualReviewDraft() throws {
        continueAfterFailure = false
        var root = URL(fileURLWithPath: #filePath)
        root.deleteLastPathComponent(); root.deleteLastPathComponent()
        let source = root.appendingPathComponent("TestFixtures/OCR/Generated/image-only-utility-bill.pdf")
        let before = try Data(contentsOf: source)
        let app = XCUIApplication()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "--ui-reset-preferences"]
        app.launchEnvironment["DOCVAULT_UI_TEST_LIBRARY"] = UUID().uuidString
        app.launch(); app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
        let importer = app.buttons["importInboxPDF"]
        XCTAssertTrue(importer.waitForExistence(timeout: 10))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: importer)
        waitForExpectations(timeout: 10)
        importer.click()
        XCTAssertTrue(app.sheets.firstMatch.waitForExistence(timeout: 10) || app.dialogs.firstMatch.exists)
        app.typeKey("g", modifierFlags: [.command, .shift]); app.typeKey("a", modifierFlags: .command)
        app.typeText(source.path); app.typeKey(.return, modifierFlags: [])
        let open = app.buttons["Open"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 15)); open.click()
        let filename = app.textFields["reviewFilename"]
        XCTAssertTrue(filename.waitForExistence(timeout: 10))
        filename.click(); app.typeKey("a", modifierFlags: .command); filename.typeText("Human review name.pdf")
        app.buttons["extractionControls"].firstMatch.click()
        XCTAssertTrue(app.descendants(matching: .any)["analysisMode"].firstMatch.waitForExistence(timeout: 5))
        revealInspectorElement(app.buttons["extractInboxDocument"], app: app)
        app.buttons["extractInboxDocument"].click()
        let summary = app.staticTexts["extractionSummary"]
        expectation(for: NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "OCR 1", "OCR 1"), evaluatedWith: summary)
        waitForExpectations(timeout: 90)
        XCTAssertEqual(app.textFields["reviewFilename"].value as? String, "Human review name.pdf")
        app.descendants(matching: .any)["analysisMode"].firstMatch.click()
        app.menuItems["Deep Analysis"].click()
        app.buttons["analyzeInboxDocument"].click()
        if app.buttons["cancelExtraction"].waitForExistence(timeout: 5) { snapshot(app, "07-processing-progress") }
        let coverage = app.staticTexts["analysisCoverage"]
        XCTAssertTrue(coverage.waitForExistence(timeout: 120))
        expectation(for: NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Deep Analysis", "Deep Analysis"), evaluatedWith: coverage)
        waitForExpectations(timeout: 10)
        XCTAssertEqual(app.textFields["reviewFilename"].value as? String, "Human review name.pdf")
        revealInspectorElement(app.descendants(matching: .any)["extractionMode"].firstMatch, app: app)
        app.descendants(matching: .any)["extractionMode"].firstMatch.click()
        app.menuItems["Existing text only"].click()
        XCTAssertEqual(app.popUpButtons["extractionMode"].value as? String, "Existing text only")
        revealInspectorElement(app.buttons["extractInboxDocument"], app: app)
        app.buttons["extractInboxDocument"].click()
        expectation(for: NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Failed/skipped 1", "Failed/skipped 1"), evaluatedWith: summary)
        waitForExpectations(timeout: 15)
        XCTAssertEqual(app.textFields["reviewFilename"].value as? String, "Human review name.pdf")
        let screenshot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        screenshot.name = "OCR mode and preserved review draft"; screenshot.lifetime = .keepAlways; add(screenshot)
        XCTAssertEqual(try Data(contentsOf: source), before)
        app.terminate()
    }

    @MainActor
    func testWorkspaceNavigationDraftsAndVisualStates() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "--demonstration", "--ui-reset-preferences", "--ui-window-validation"]
        app.launchEnvironment["DOCVAULT_UI_TEST_LIBRARY"] = UUID().uuidString
        app.launch(); app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
        app.menuBars.menuBarItems["UI Test Window"].click(); app.menuItems["Standard Workspace"].click()
        XCTAssertTrue(app.staticTexts["Northstar Energy electricity statement November 2026.pdf"].firstMatch.waitForExistence(timeout: 30))
        app.staticTexts["Northstar Energy electricity statement November 2026.pdf"].firstMatch.click()
        let filename = app.textFields["reviewFilename"]
        XCTAssertTrue(filename.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["pdfPageCount"].waitForExistence(timeout: 10))
        snapshot(app, "01-light-workspace-inspector")
        app.descendants(matching: .any)["sidebar-inbox"].firstMatch.click()
        XCTAssertTrue(app.staticTexts["Northstar Energy electricity statement November 2026.pdf"].firstMatch.waitForExistence(timeout: 10))
        app.staticTexts["Northstar Energy electricity statement November 2026.pdf"].firstMatch.click()
        expectation(for: NSPredicate(format: "value == %@", "Northstar Energy electricity statement November 2026.pdf"), evaluatedWith: filename)
        waitForExpectations(timeout: 10)
        snapshot(app, "00-inbox-awaiting-review")
        filename.click(); app.typeKey("a", modifierFlags: .command); filename.typeText("Northstar manually reviewed electricity bill.pdf")
        app.staticTexts["Cedar Mutual home insurance coverage 2026–2027.pdf"].firstMatch.click()
        XCTAssertTrue(filename.waitForExistence(timeout: 10))
        expectation(for: NSPredicate(format: "value == %@", "Cedar Mutual home insurance coverage 2026–2027.pdf"), evaluatedWith: filename)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(app.staticTexts["Northstar manually reviewed electricity bill.pdf"].firstMatch.waitForExistence(timeout: 10))
        app.staticTexts["Northstar manually reviewed electricity bill.pdf"].firstMatch.click()
        expectation(for: NSPredicate(format: "value == %@", "Northstar manually reviewed electricity bill.pdf"), evaluatedWith: filename)
        waitForExpectations(timeout: 10)
        XCTAssertEqual(filename.value as? String, "Northstar manually reviewed electricity bill.pdf")
        app.buttons["toggleInspector"].click()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: filename)
        waitForExpectations(timeout: 5)
        app.descendants(matching: .any)["pdfZoomMenu"].firstMatch.click(); app.menuItems["Fit to Page"].click()
        snapshot(app, "02-light-inspector-collapsed")
        app.typeKey("i", modifierFlags: [.command, .option])
        XCTAssertTrue(filename.waitForExistence(timeout: 5))
        app.staticTexts["Northstar manually reviewed electricity bill.pdf"].firstMatch.click()
        app.typeKey(.upArrow, modifierFlags: [])
        expectation(for: NSPredicate(format: "value == %@", "Cedar Mutual home insurance coverage 2026–2027.pdf"), evaluatedWith: filename)
        waitForExpectations(timeout: 10)
        app.typeKey(.downArrow, modifierFlags: [])
        expectation(for: NSPredicate(format: "value == %@", "Northstar manually reviewed electricity bill.pdf"), evaluatedWith: filename)
        waitForExpectations(timeout: 10)
        app.descendants(matching: .any)["pdfZoomMenu"].firstMatch.click()
        app.menuItems["Fit to Width"].click()
        XCTAssertTrue(app.buttons["Next page"].exists)
        app.descendants(matching: .any)["sidebar-saved"].firstMatch.click()
        app.staticTexts["Paper and Pine brass desk lamp purchase December 2026.pdf"].firstMatch.click()
        XCTAssertTrue(app.staticTexts["Saved · Original preserved"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["approveInboxDocument"].exists)
        snapshot(app, "03-saved-document")
        app.descendants(matching: .any)["sidebar-all"].firstMatch.click()
        let filter = app.textFields["metadataFilter"]
        filter.click(); filter.typeText("LA-240")
        XCTAssertTrue(app.staticTexts["Lumen Audio LA-240 wireless speaker owner's manual.pdf"].firstMatch.exists)
        XCTAssertFalse(app.outlines["persistentDocuments"].staticTexts["Paper and Pine brass desk lamp purchase December 2026.pdf"].firstMatch.exists)
        filter.click(); app.typeKey("a", modifierFlags: .command); app.typeKey(.delete, modifierFlags: [])
        app.typeKey(",", modifierFlags: .command)
        let settings = app.windows.matching(NSPredicate(format: "title CONTAINS 'Settings' OR title == 'General' OR title == 'Appearance'")).firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        snapshot(app, "04-native-settings", window: settings)
        app.staticTexts["Appearance"].firstMatch.click()
        app.radioButtons["Dark"].click()
        settings.buttons[XCUIIdentifierCloseWindow].click()
        snapshot(app, "05-dark-workspace")
        app.typeKey(",", modifierFlags: .command)
        app.radioButtons["Light"].click()
        app.windows.matching(NSPredicate(format: "title CONTAINS 'Settings' OR title == 'Appearance'")).firstMatch.buttons[XCUIIdentifierCloseWindow].click()
        let window = app.windows.firstMatch
        let originalSize = window.frame.size
        app.menuBars.menuBarItems["UI Test Window"].click(); app.menuItems["Large Workspace"].click()
        XCTAssertGreaterThan(window.frame.width, 1400)
        XCTAssertGreaterThan(window.frame.height, min(900, originalSize.height - 10))
        snapshot(app, "11-large-workspace")
        app.menuBars.menuBarItems["UI Test Window"].click(); app.menuItems["Compact Workspace"].click()
        XCTAssertLessThan(window.frame.width, originalSize.width - 200)
        XCTAssertLessThan(window.frame.height, originalSize.height - 100)
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.staticTexts["savedFilename"])
        waitForExpectations(timeout: 10)
        snapshot(app, "06-narrow-workspace")
        app.typeKey("i", modifierFlags: [.command, .option])
        XCTAssertTrue(app.sheets.firstMatch.waitForExistence(timeout: 5))
        snapshot(app, "10-compact-inspector")
        app.typeKey(.escape, modifierFlags: [])
        app.terminate()
    }

    @MainActor
    func testCancellationRecoveryAndInspectorPersistence() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "--demonstration", "--ui-reset-preferences", "--ui-window-validation"]
        app.launchEnvironment["DOCVAULT_UI_TEST_LIBRARY"] = UUID().uuidString
        app.launch(); app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
        let utility = app.staticTexts["Northstar Energy electricity statement November 2026.pdf"].firstMatch
        XCTAssertTrue(utility.waitForExistence(timeout: 30)); utility.click()
        let filename = app.textFields["reviewFilename"]
        XCTAssertTrue(filename.waitForExistence(timeout: 10))
        app.buttons["cancelInboxImport"].click()
        app.buttons["Cancel Import"].click()
        XCTAssertTrue(app.buttons["Restore to Inbox"].waitForExistence(timeout: 10))
        app.descendants(matching: .any)["sidebar-cancelled"].firstMatch.click()
        app.terminate(); app.launch(); app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
        app.descendants(matching: .any)["sidebar-cancelled"].firstMatch.click()
        XCTAssertTrue(utility.waitForExistence(timeout: 15)); utility.click()
        XCTAssertTrue(app.buttons["Restore to Inbox"].waitForExistence(timeout: 10))
        app.buttons["Restore to Inbox"].click()
        XCTAssertTrue(filename.waitForExistence(timeout: 10))
        XCTAssertEqual(filename.value as? String, "Northstar Energy electricity statement November 2026.pdf")
        app.buttons["toggleInspector"].click()
        let window = app.windows.firstMatch
        let initialSize = window.frame.size
        app.menuBars.menuBarItems["UI Test Window"].click(); app.menuItems["Review Workspace"].click()
        XCTAssertLessThan(window.frame.width, initialSize.width - 100)
        XCTAssertLessThan(window.frame.height, initialSize.height - 50)
        let divider = app.splitters.firstMatch
        let point = divider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        point.press(forDuration: 0.2, thenDragTo: point.withOffset(CGVector(dx: 35, dy: 0)))
        let sidebarEdge = divider.frame.midX
        app.launchArguments = ["--demonstration"]
        let size = app.windows.firstMatch.frame.size
        app.terminate(); app.launch(); app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
        XCTAssertTrue(app.descendants(matching: .any)["sidebar-inbox"].firstMatch.waitForExistence(timeout: 15))
        app.descendants(matching: .any)["sidebar-inbox"].firstMatch.click()
        XCTAssertTrue(utility.waitForExistence(timeout: 10)); utility.click()
        XCTAssertFalse(filename.exists)
        XCTAssertEqual(app.windows.firstMatch.frame.width, size.width, accuracy: 8)
        XCTAssertEqual(app.windows.firstMatch.frame.height, size.height, accuracy: 8)
        XCTAssertEqual(app.splitters.firstMatch.frame.midX, sidebarEdge, accuracy: 8)
        app.typeKey("i", modifierFlags: [.command, .option])
        XCTAssertTrue(filename.waitForExistence(timeout: 5))
        app.terminate()
    }

    @MainActor
    func testProcessingCancellationRetainsDraftAndDoesNotStealSelection() throws {
        continueAfterFailure = false
        var root = URL(fileURLWithPath: #filePath); root.deleteLastPathComponent(); root.deleteLastPathComponent()
        let fixture = try XCTUnwrap(PDFDocument(url: root.appendingPathComponent("TestFixtures/OCR/Generated/image-only-utility-bill.pdf")))
        let document = PDFDocument()
        for index in 0..<200 { document.insert(try XCTUnwrap(fixture.page(at: 0)?.copy() as? PDFPage), at: index) }
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("Fictional OCR cancellation \(UUID().uuidString).pdf")
        XCTAssertTrue(document.write(to: source)); defer { try? FileManager.default.removeItem(at: source) }
        let original = try Data(contentsOf: source)
        let app = XCUIApplication()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "--demonstration", "--ui-reset-preferences"]
        app.launchEnvironment["DOCVAULT_UI_TEST_LIBRARY"] = UUID().uuidString
        app.launch(); app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
        let importer = app.buttons["importInboxPDF"]
        XCTAssertTrue(importer.waitForExistence(timeout: 30))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: importer); waitForExpectations(timeout: 30)
        importer.click()
        XCTAssertTrue(app.sheets.firstMatch.waitForExistence(timeout: 10) || app.dialogs.firstMatch.exists)
        app.typeKey("g", modifierFlags: [.command, .shift]); app.typeKey("a", modifierFlags: .command)
        app.typeText(source.path); app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.buttons["Open"].firstMatch.waitForExistence(timeout: 15)); app.buttons["Open"].firstMatch.click()
        let filename = app.textFields["reviewFilename"]
        XCTAssertTrue(filename.waitForExistence(timeout: 15))
        filename.click(); app.typeKey("a", modifierFlags: .command); filename.typeText("Retained OCR cancellation draft.pdf")
        app.buttons["extractionControls"].click()
        revealInspectorElement(app.descendants(matching: .any)["extractionMode"].firstMatch, app: app)
        app.descendants(matching: .any)["extractionMode"].firstMatch.click(); app.menuItems["Force OCR"].click()
        revealInspectorElement(app.buttons["extractInboxDocument"], app: app)
        app.buttons["extractInboxDocument"].click()
        let cancel = app.buttons["cancelProcessingToolbar"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 15))
        XCTAssertFalse(app.textFields["newTagEntry"].isEnabled)
        snapshot(app, "08-extraction-progress")
        app.staticTexts["Northstar Energy electricity statement November 2026.pdf"].firstMatch.click()
        expectation(for: NSPredicate(format: "value == %@", "Northstar Energy electricity statement November 2026.pdf"), evaluatedWith: filename)
        waitForExpectations(timeout: 10)
        cancel.click()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: cancel); waitForExpectations(timeout: 30)
        XCTAssertEqual(filename.value as? String, "Northstar Energy electricity statement November 2026.pdf")
        app.terminate(); app.launch(); app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
        let retained = app.staticTexts["Retained OCR cancellation draft.pdf"].firstMatch
        XCTAssertTrue(retained.waitForExistence(timeout: 15)); retained.click()
        XCTAssertTrue(filename.waitForExistence(timeout: 10))
        XCTAssertEqual(filename.value as? String, "Retained OCR cancellation draft.pdf")
        XCTAssertEqual(try Data(contentsOf: source), original)
        app.terminate()
    }

    @MainActor
    func testFailedDraftWriteKeepsEditsAndBlocksSelection() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "--demonstration", "--ui-reset-preferences", "--ui-fail-draft-save"]
        app.launchEnvironment["DOCVAULT_UI_TEST_LIBRARY"] = UUID().uuidString
        app.launch(); app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
        let utility = app.staticTexts["Northstar Energy electricity statement November 2026.pdf"].firstMatch
        XCTAssertTrue(utility.waitForExistence(timeout: 30)); utility.click()
        let filename = app.textFields["reviewFilename"]
        XCTAssertTrue(filename.waitForExistence(timeout: 10))
        filename.click(); app.typeKey("a", modifierFlags: .command); filename.typeText("Unsaved manual review remains open.pdf")
        app.staticTexts["Cedar Mutual home insurance coverage 2026–2027.pdf"].firstMatch.click()
        XCTAssertEqual(filename.value as? String, "Unsaved manual review remains open.pdf")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "value CONTAINS 'Your review draft could not be saved' OR label CONTAINS 'Your review draft could not be saved'")).firstMatch.waitForExistence(timeout: 10))
        app.terminate()
    }

    @MainActor
    func testRecordWorkspaceAccessibilityAudit() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "--demonstration", "--ui-reset-preferences"]
        app.launchEnvironment["DOCVAULT_UI_TEST_LIBRARY"] = UUID().uuidString
        app.launch(); app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
        let utility = app.staticTexts["Northstar Energy electricity statement November 2026.pdf"].firstMatch
        XCTAssertTrue(utility.waitForExistence(timeout: 30)); utility.click()
        XCTAssertTrue(app.textFields["reviewFilename"].waitForExistence(timeout: 10))
        for appearance in ["Light", "Dark"] {
            app.typeKey(",", modifierFlags: .command)
            let settings = app.windows.matching(NSPredicate(format: "title CONTAINS 'Settings' OR title == 'General' OR title == 'Appearance'")).firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 10))
            app.staticTexts["Appearance"].firstMatch.click()
            app.radioButtons[appearance].click()
            settings.buttons[XCUIIdentifierCloseWindow].click()
            for state in ["primary", "information", "secondary"] {
                let disclosure = state == "information" ? "section-Document Information" : "section-Additional Metadata"
                if state != "primary" {
                    revealInspectorElement(app.buttons[disclosure], app: app)
                    app.buttons[disclosure].click()
                    let field = state == "information" ? app.textFields["Amount (decimal)"] : app.textFields["Currency code"]
                    revealInspectorElement(field, app: app)
                }
                var observations: [String] = []
                let previewFrame = app.descendants(matching: .any)["documentPDFPreview"].firstMatch.frame
                try app.performAccessibilityAudit(for: [.contrast, .sufficientElementDescription]) { issue in
                    let element = issue.element
                    let category: String
                    if let element, !element.frame.isEmpty, previewFrame.contains(element.frame) {
                        category = "PDF area (source content or PDFKit; inspect individually)"
                    } else if let element, !element.isEnabled, [.group, .splitGroup, .scrollView].contains(element.elementType) {
                        category = "Framework structural container"
                    } else { category = "Application / requires investigation" }
                    observations.append("\(category): \(issue.compactDescription); type=\(element?.elementType.rawValue ?? 0); id=\(element?.identifier ?? ""); label=\(element?.label ?? ""); value=\(String(describing: element?.value)); enabled=\(element?.isEnabled ?? false); frame=\(String(describing: element?.frame))")
                    return true // Observational audit: every finding is retained, never asserted as passing.
                }
                let stateName = "\(appearance)-\(state)"
                let audit = XCTAttachment(string: "Raw findings: \(observations.count)\n" + observations.joined(separator: "\n"))
                audit.name = "Refinement accessibility \(stateName)"; audit.lifetime = .keepAlways; add(audit)
                snapshot(app, "audit-\(stateName)")
                if state != "primary" {
                    revealInspectorElement(app.buttons[disclosure], app: app)
                    app.buttons[disclosure].click()
                }
                revealInspectorElement(app.textFields["reviewFilename"], app: app)
            }
        }
        app.terminate()
    }

    @MainActor
    func testReviewTagsDisplayPreferencesAndDates() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "--demonstration", "--ui-reset-preferences", "--ui-window-validation", "-AppleLocale", "en_US"]
        app.launchEnvironment["DOCVAULT_UI_TEST_LIBRARY"] = UUID().uuidString
        app.launch(); app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
        let original = "Northstar Energy electricity statement November 2026.pdf"
        XCTAssertTrue(app.staticTexts[original].firstMatch.waitForExistence(timeout: 30))
        app.menuBars.menuBarItems["UI Test Window"].click(); app.menuItems["Standard Workspace"].click()
        app.staticTexts[original].firstMatch.click()
        XCTAssertTrue(app.textFields["reviewFilename"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.textFields["reviewTitle"].exists)
        XCTAssertTrue(app.textFields["reviewSummary"].exists)
        let entry = app.textFields["newTagEntry"]
        entry.click(); entry.typeText("Keyboard tag"); app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.buttons["Remove tag Keyboard tag"].exists)
        entry.click(); entry.typeText("Mouse tagx"); app.typeKey(.delete, modifierFlags: []); app.buttons["addTag"].click()
        XCTAssertTrue(app.buttons["Remove tag Mouse tag"].exists)
        entry.click(); app.typeKey(.delete, modifierFlags: [])
        XCTAssertFalse(app.buttons["Remove tag Mouse tag"].exists)
        app.buttons["Remove tag Keyboard tag"].click()
        XCTAssertFalse(app.buttons["Remove tag Keyboard tag"].exists)
        entry.click(); entry.typeText("Keep my tag"); app.typeKey(.return, modifierFlags: [])
        app.staticTexts["Cedar Mutual home insurance coverage 2026–2027.pdf"].firstMatch.click()
        app.staticTexts[original].firstMatch.click()
        XCTAssertTrue(app.buttons["Remove tag Keep my tag"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Remove tag demonstration"].exists)
        app.buttons["section-Additional Metadata"].click()
        XCTAssertTrue(app.textFields["reviewTitle"].exists)
        app.buttons["section-Additional Metadata"].click()
        XCTAssertTrue(app.outlines["persistentDocuments"].staticTexts["November 2026"].firstMatch.exists)
        snapshot(app, "refinement-detailed-review")
        app.descendants(matching: .any)["listDisplayMenu"].firstMatch.click(); app.menuItems["Compact"].click()
        app.descendants(matching: .any)["listDisplayMenu"].firstMatch.click(); app.menuItems["Hide PDF extensions"].click()
        let list = app.outlines["persistentDocuments"]
        XCTAssertTrue(list.staticTexts["Northstar Energy electricity statement November 2026"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(list.staticTexts[original].exists)
        XCTAssertEqual(app.textFields["reviewFilename"].value as? String, original)
        snapshot(app, "refinement-compact-review")
        app.terminate()
        app.launchArguments.removeAll { $0 == "--ui-reset-preferences" }
        app.launch(); app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
        XCTAssertTrue(list.staticTexts["Northstar Energy electricity statement November 2026"].firstMatch.waitForExistence(timeout: 30))
        XCTAssertFalse(list.staticTexts["Awaiting review"].exists, "Compact display must persist after relaunch")
        list.staticTexts["Northstar Energy electricity statement November 2026"].firstMatch.click()
        XCTAssertTrue(app.buttons["Remove tag Keep my tag"].waitForExistence(timeout: 10))
        app.buttons["approveInboxDocument"].click()
        XCTAssertTrue(app.staticTexts["savedFilename"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["savedFilename"].value as? String, original)
        XCTAssertTrue(app.staticTexts["Keep my tag"].exists)
        XCTAssertFalse(app.textFields["newTagEntry"].exists)
        app.buttons["section-Document Information"].click()
        XCTAssertTrue(app.scrollViews["metadataInspector"].staticTexts["November 2026"].firstMatch.exists)
        snapshot(app, "refinement-saved-information")
        app.terminate()
    }

    @MainActor
    func testPersistentNotebookManagementAndApprovedMove() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "--demonstration", "--ui-reset-preferences", "--ui-window-validation", "--ui-ai-unavailable"]
        app.launchEnvironment["DOCVAULT_UI_TEST_LIBRARY"] = UUID().uuidString
        app.launch(); app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
        let documentName = "Northstar Energy electricity statement November 2026.pdf"
        XCTAssertTrue(app.staticTexts[documentName].firstMatch.waitForExistence(timeout: 30))
        app.menuBars.menuBarItems["UI Test Window"].click(); app.menuItems["Standard Workspace"].click()
        snapshot(app, "notebooks-01-persistent-sidebar")
        app.typeKey("n", modifierFlags: [.command, .shift])
        let entry = app.textFields["notebookNameEntry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        snapshot(app, "notebooks-02-new-dialog")
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.staticTexts["notebookValidationError"].waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertFalse(entry.exists)
        app.buttons["newNotebookSidebar"].click()
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        let destination = "家族 / Bill's Papers"
        entry.typeText(destination); app.typeKey(.return, modifierFlags: [])
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: entry); waitForExpectations(timeout: 10)
        notebookSidebar(destination, app: app).click()
        XCTAssertTrue(app.staticTexts["This notebook is empty"].waitForExistence(timeout: 5))
        snapshot(app, "notebooks-03-empty-notebook")
        app.descendants(matching: .any)["sidebar-all"].firstMatch.click()
        app.staticTexts[documentName].firstMatch.click()
        XCTAssertTrue(app.textFields["reviewFilename"].waitForExistence(timeout: 5))
        app.buttons["newNotebookDuringReview"].click()
        XCTAssertTrue(entry.waitForExistence(timeout: 5)); entry.typeText("Fictional Utilities"); app.typeKey(.return, modifierFlags: [])
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: entry); waitForExpectations(timeout: 10)
        XCTAssertEqual(app.popUpButtons["reviewNotebook"].value as? String, "Fictional Utilities")
        snapshot(app, "notebooks-04-review-assignment")
        app.terminate(); app.launchArguments.removeAll { $0 == "--ui-reset-preferences" }
        app.launch(); app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
        XCTAssertTrue(app.staticTexts[documentName].firstMatch.waitForExistence(timeout: 30)); app.staticTexts[documentName].firstMatch.click()
        XCTAssertTrue(app.popUpButtons["reviewNotebook"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.popUpButtons["reviewNotebook"].value as? String, "Fictional Utilities")
        app.buttons["approveInboxDocument"].click()
        XCTAssertTrue(app.staticTexts["savedFilename"].waitForExistence(timeout: 10))
        notebookSidebar("Fictional Utilities", app: app).click()
        XCTAssertTrue(app.outlines["persistentDocuments"].staticTexts[documentName].exists)
        snapshot(app, "notebooks-05-containing-document")
        notebookSidebar("Fictional Utilities", app: app).rightClick(); app.menuItems["Rename…"].click()
        XCTAssertTrue(entry.waitForExistence(timeout: 5)); XCTAssertEqual(entry.value as? String, "Fictional Utilities")
        snapshot(app, "notebooks-06-rename-dialog")
        entry.click(); app.typeKey("a", modifierFlags: .command); entry.typeText(destination); app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.staticTexts["notebookValidationError"].waitForExistence(timeout: 5))
        entry.click(); app.typeKey("a", modifierFlags: .command); entry.typeText("Fictional Utilities Renamed"); app.typeKey(.return, modifierFlags: [])
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: entry); waitForExpectations(timeout: 10)
        XCTAssertTrue(app.staticTexts["Fictional Utilities Renamed"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["A notebook with that name already exists (ignoring case and surrounding spaces). Choose another name."].exists)
        XCTAssertTrue(app.outlines["persistentDocuments"].staticTexts[documentName].exists)
        app.buttons["moveApprovedNotebook"].click()
        XCTAssertTrue(app.popUpButtons["moveNotebookPicker"].waitForExistence(timeout: 5))
        snapshot(app, "notebooks-07-move-confirmation")
        app.popUpButtons["moveNotebookPicker"].click(); app.menuItems[destination].click()
        app.buttons["saveNotebookAction"].click()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.popUpButtons["moveNotebookPicker"]); waitForExpectations(timeout: 10)
        notebookSidebar(destination, app: app).click()
        XCTAssertTrue(app.outlines["persistentDocuments"].staticTexts[documentName].waitForExistence(timeout: 5))
        app.outlines["persistentDocuments"].staticTexts[documentName].click()
        XCTAssertTrue(app.staticTexts["savedFilename"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["savedFilename"].value as? String, documentName)
        snapshot(app, "notebooks-08-moved-document-light")
        let filter = app.textFields["metadataFilter"]
        filter.click(); filter.typeText("no matching notebook document")
        XCTAssertTrue(app.staticTexts["No matching filenames or titles"].waitForExistence(timeout: 5))
        filter.click(); app.typeKey("a", modifierFlags: .command); app.typeKey(.delete, modifierFlags: [])
        app.typeKey(",", modifierFlags: .command)
        let settings = app.windows.matching(NSPredicate(format: "title CONTAINS 'Settings' OR title == 'General' OR title == 'Appearance'")).firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10)); app.staticTexts["Appearance"].firstMatch.click(); app.radioButtons["Dark"].click()
        settings.buttons[XCUIIdentifierCloseWindow].click()
        snapshot(app, "notebooks-09-moved-document-dark")
        app.terminate(); app.launch(); app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
        XCTAssertTrue(app.outlines["persistentDocuments"].staticTexts[documentName].waitForExistence(timeout: 30))
        XCTAssertFalse(app.outlines["persistentDocuments"].staticTexts["Cedar Mutual home insurance coverage 2026–2027.pdf"].exists)
        XCTAssertTrue(app.staticTexts["Fictional Utilities Renamed"].firstMatch.exists)
        app.terminate()
    }

    @MainActor
    func testNotebookCreationFromNarrowReviewInspector() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "--demonstration", "--ui-reset-preferences", "--ui-window-validation", "--ui-ai-unavailable"]
        app.launchEnvironment["DOCVAULT_UI_TEST_LIBRARY"] = UUID().uuidString
        app.launch(); app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
        let name = "Northstar Energy electricity statement November 2026.pdf"
        XCTAssertTrue(app.staticTexts[name].firstMatch.waitForExistence(timeout: 30)); app.staticTexts[name].firstMatch.click()
        XCTAssertTrue(app.textFields["reviewFilename"].waitForExistence(timeout: 5))
        app.menuBars.menuBarItems["UI Test Window"].click(); app.menuItems["Compact Workspace"].click()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.textFields["reviewFilename"]); waitForExpectations(timeout: 10)
        app.typeKey("i", modifierFlags: [.command, .option])
        XCTAssertTrue(app.buttons["newNotebookDuringReview"].waitForExistence(timeout: 5))
        app.buttons["newNotebookDuringReview"].click()
        let entry = app.textFields["notebookNameEntry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        snapshot(app, "notebooks-10-narrow-create-dialog")
        entry.typeText("Fictional Compact Review"); app.typeKey(.return, modifierFlags: [])
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: entry); waitForExpectations(timeout: 10)
        XCTAssertEqual(app.popUpButtons["reviewNotebook"].value as? String, "Fictional Compact Review")
        snapshot(app, "notebooks-11-narrow-review-assigned")
        app.typeKey(.escape, modifierFlags: [])
        app.terminate()
    }

    @MainActor private func notebookSidebar(_ name: String, app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'notebook-' AND (value == %@ OR label == %@)", name, name)).firstMatch
    }

    // macOS XCTest may synthesize a click for an offscreen SwiftUI child without scrolling it.
    // Scroll the actual inspector and verify geometry before interacting with newly expanded content.
    @MainActor private func revealInspectorElement(_ element: XCUIElement, app: XCUIApplication) {
        let scroll = app.scrollViews["metadataInspector"]
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        for _ in 0..<12 {
            let window = app.windows.firstMatch.frame
            let footer = app.buttons["approveInboxDocument"]
            let bottom = footer.exists ? footer.frame.minY - 18 : window.maxY - 60
            let viewport = CGRect(x: window.minX, y: window.minY + 110, width: window.width, height: bottom - window.minY - 110)
            let bounds = scroll.frame.intersection(viewport).insetBy(dx: 0, dy: 12)
            let frame = element.frame
            if frame.minY >= bounds.minY && frame.maxY <= bounds.maxY { return }
            scroll.scroll(byDeltaX: 0, deltaY: frame.maxY > bounds.maxY ? -180 : 180)
        }
        XCTFail("Inspector element did not enter visible scroll area: \(element.identifier)")
    }

    @MainActor private func snapshot(_ app: XCUIApplication, _ name: String, window: XCUIElement? = nil) {
        let target = window ?? app.windows.firstMatch
        let geometry = XCTAttachment(string: "\(name): \(target.frame)")
        geometry.name = name + "-geometry"; geometry.lifetime = .keepAlways; add(geometry)
        let attachment = XCTAttachment(screenshot: target.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }

    @MainActor private func pasteText(_ text: String, into app: XCUIApplication) {
        let clipboard = NSPasteboard.general
        let original = (clipboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
        defer {
            clipboard.clearContents()
            let items = original.map { values in
                let item = NSPasteboardItem()
                for (type, data) in values { item.setData(data, forType: type) }
                return item
            }
            clipboard.writeObjects(items)
        }
        clipboard.clearContents(); clipboard.setString(text, forType: .string)
        app.typeKey("v", modifierFlags: .command)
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
