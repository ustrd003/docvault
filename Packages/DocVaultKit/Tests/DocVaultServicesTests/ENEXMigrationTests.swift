import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

private func migrationRoot() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("MigrationTestLibraries/\(UUID())") }
private func migrationFixture(_ name: String = "representative.enex") -> URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Tests/Fixtures/ENEX/\(name)")
}
private func simpleExport(_ notes: [String], attributes: String = "") throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).enex")
    try Data(("<en-export \(attributes)>" + notes.joined() + "</en-export>").utf8).write(to: url); return url
}
private func syntheticNote(_ title: String = "Same title", enml: String = "<en-note>Fictional content</en-note>", tags: String = "", resource: String = "", extras: String = "") -> String {
    "<note><title>\(title)</title><created>20260101T120000Z</created><updated>20261208T120000Z</updated><content><![CDATA[\(enml)]]></content>\(tags)\(extras)\(resource)</note>"
}
@Test func migrationPreservesCompleteContentMappingAndSource() async throws {
    let root = migrationRoot(); defer { try? FileManager.default.removeItem(at: root) }
    let store = try await LocalLibraryStore.openMigrationTestLibrary(at: root)
    try await store.organizeNotebooks(.createGroup(name: "Fictional", parent: nil))
    let groupID = try #require(await store.snapshot().notebookCatalog.groups.first?.id)
    let notebook = try await store.createNotebook(name: "Mapped", parentGroupID: groupID)
    _ = try await store.performTagOperation(.create("Existing"))
    let existing = try #require(await store.snapshot().tagCatalog.active.first?.id)
    let longENML = "\n  <?xml version=\"1.0\"?><en-note>" + String(repeating:"Synthetic preserved text. ",count:100000) + "</en-note>"
    let resource = "<resource><data encoding='base64'>aGVsbG8=</data><mime>application/x-fictional</mime><width>100</width><height>200</height><resource-attributes><file-name>../../unsafe.bin</file-name><future><value>preserve</value></future></resource-attributes></resource>"
    let source = try simpleExport([syntheticNote(enml: longENML, tags: "<tag>Legacy</tag><tag>New spelling</tag>", resource: resource, extras: "<future attr='original'><nested>Keep this</nested></future><note-attributes><source-url>https://example.invalid/never-fetch</source-url></note-attributes>")]); defer { try? FileManager.default.removeItem(at: source) }
    let original = try Data(contentsOf: source)
    let mapping = ENEXMigrationMapping(notebookID: notebook.id, parentGroupID: groupID, tagPolicy: .preserveDistinctSpellings, tags: [.init(source:"Legacy",targetID:existing)])
    let report = try await store.migrateENEX(from: source, mapping: mapping)
    #expect(report.total == 1 && report.imported == 1 && report.failed == 0 && report.unresolved == 0)
    let snapshot = try await store.snapshot(), record = try #require(snapshot.documents.first), provenance = try #require(record.migration)
    #expect(record.approved?.tags.first == "Existing"); #expect(record.approved?.notebookID == notebook.id); #expect(record.approved?.tagIDs?.first == existing)
    #expect(snapshot.tagCatalog.active.contains { $0.name == "New spelling" })
    #expect(provenance.kind == .composite); #expect(provenance.sourceCreated == "20260101T120000Z")
    #expect(provenance.sourceAttributes["note-attributes/source-url"] == "https://example.invalid/never-fetch")
    let resourceRecord = try #require(provenance.resources.first)
    #expect(resourceRecord.attributes["width"] == "100" && resourceRecord.attributes["height"] == "200")
    #expect(resourceRecord.originalFilename == "../../unsafe.bin")
    let base = root.appendingPathComponent("documents/\(record.id)")
    #expect(try String(contentsOf: base.appendingPathComponent("content.enml"),encoding:.utf8) == longENML)
    #expect(try Data(contentsOf: base.appendingPathComponent(resourceRecord.file!.path)) == Data("hello".utf8))
    #expect(try String(contentsOf: base.appendingPathComponent("source-note.xml"),encoding:.utf8).contains("<nested>Keep this</nested>"))
    #expect(try Data(contentsOf: source) == original)
    #expect(try Data(contentsOf: root.appendingPathComponent(provenance.archivePath)) == original)
    #expect(throws: (any Error).self) { try MetadataCodec.decode(Data("{}".utf8)) }
    do { _ = try await store.beginProcessing(record.id, extractingSavedDocument: true); Issue.record("Migrated record entered AI/OCR pipeline") } catch { }
    await store.close()
    let reopened = try await LocalLibraryStore.openMigrationTestLibrary(at: root)
    #expect(try await reopened.snapshot().documents.count == 1); await reopened.close()
}
@Test func migrationRepeatAndOverlapNeverDeduplicateByTitleOrAttachment() async throws {
    let root = migrationRoot(); defer { try? FileManager.default.removeItem(at: root) }
    let store = try await LocalLibraryStore.openMigrationTestLibrary(at: root), notebook = try await store.createNotebook(name:"Mapped")
    let notes = [syntheticNote(), syntheticNote(enml:"<en-note>A different note with the same title.</en-note>")]
    let source = try simpleExport(notes), overlap = try simpleExport(notes, attributes:"application='Different export'")
    defer { try? FileManager.default.removeItem(at: source); try? FileManager.default.removeItem(at: overlap) }
    let mapping = ENEXMigrationMapping(notebookID:notebook.id)
    #expect(try await store.migrateENEX(from:source,mapping:mapping).imported == 2)
    let firstIDs = Set(try await store.snapshot().documents.map(\.id))
    let repeated = try await store.migrateENEX(from:source,mapping:mapping)
    #expect(repeated.imported == 0 && repeated.alreadyImported == 2)
    #expect(Set(try await store.snapshot().documents.map(\.id)) == firstIDs)
    let unresolved = try await store.migrateENEX(from:overlap,mapping:mapping)
    #expect(unresolved.unresolved == 2 && unresolved.imported == 0)
    let chosen = try await store.resumeENEXMigration(exportSHA256:unresolved.exportSHA256,decisions:.init(skipOrdinals:[2],retainOverlapOrdinals:[1]))
    #expect(chosen.imported == 1 && chosen.skipped == 1)
    let repeatedDecision = try await store.resumeENEXMigration(exportSHA256:unresolved.exportSHA256)
    #expect(repeatedDecision.alreadyImported == 1 && repeatedDecision.skipped == 1 && repeatedDecision.unresolved == 0)
    #expect(try await store.snapshot().documents.count == 3); await store.close()
}
private enum MigrationInterruption: Error { case simulated }
@Test func migrationRecoversPublishedDirectoryBeforeCheckpointAndCancellation() async throws {
    let root = migrationRoot(); defer { try? FileManager.default.removeItem(at: root) }
    let source = try simpleExport([syntheticNote("One"),syntheticNote("Two")]); defer { try? FileManager.default.removeItem(at: source) }
    let store = try await LocalLibraryStore.openMigrationTestLibrary(at: root), notebook = try await store.createNotebook(name:"Mapped")
    let mapping = ENEXMigrationMapping(notebookID:notebook.id)
    let earlyCancel = try await store.migrateENEX(from:source,mapping:mapping,cancelled:{ true })
    #expect(earlyCancel.cancelled && !earlyCancel.totalIsKnown)
    do { _ = try await store.migrateENEX(from:source,mapping:mapping,fault:{ point in if case .afterPublication(1) = point { throw MigrationInterruption.simulated } }); Issue.record("Expected interruption") } catch MigrationInterruption.simulated { }
    let published = try #require(await store.snapshot().documents.first?.id)
    let hash = try LocalLibraryStore.checksum(of:source); await store.close()
    let reopened = try await LocalLibraryStore.openMigrationTestLibrary(at:root)
    let cancelled = try await reopened.resumeENEXMigration(exportSHA256:hash,cancelled:{ true })
    #expect(cancelled.cancelled && cancelled.unresolved == 1 && cancelled.alreadyImported == 1)
    let recovered = try await reopened.resumeENEXMigration(exportSHA256:hash)
    #expect(recovered.alreadyImported == 1 && recovered.imported == 1)
    #expect(try await reopened.snapshot().documents.contains { $0.id == published })
    #expect(try await reopened.snapshot().documents.count == 2); await reopened.close()
}
@Test func migrationMalformedUnsupportedAndUnmappedNotesReconcile() async throws {
    let root = migrationRoot(); defer { try? FileManager.default.removeItem(at:root) }
    let store = try await LocalLibraryStore.openMigrationTestLibrary(at:root), notebook = try await store.createNotebook(name:"Mapped")
    let source = migrationFixture(), original = try Data(contentsOf:source)
    let report = try await store.migrateENEX(from:source,mapping:.init(notebookID:notebook.id,tagPolicy:.preserveDistinctSpellings))
    #expect(report.total == 5); #expect(report.imported == 2); #expect(report.unresolved == 3)
    #expect(report.imported + report.alreadyImported + report.failed + report.skipped + report.unresolved == report.total)
    #expect(try Data(contentsOf:source) == original)
    let unmapped = try simpleExport([syntheticNote(tags:"<tag>Needs mapping</tag>")]); defer { try? FileManager.default.removeItem(at:unmapped) }
    #expect(try await store.migrateENEX(from:unmapped,mapping:.init(notebookID:notebook.id)).unresolved == 1)
    let malformed = try simpleExport(["<note>"]); defer { try? FileManager.default.removeItem(at:malformed) }
    do { _ = try await store.migrateENEX(from:malformed,mapping:.init(notebookID:notebook.id)); Issue.record("Malformed outer XML accepted") } catch { }
    let entity = try simpleExport(["<!ENTITY x SYSTEM 'file:///etc/passwd'>"]); defer { try? FileManager.default.removeItem(at:entity) }
    do { _ = try await store.migrateENEX(from:entity,mapping:.init(notebookID:notebook.id)); Issue.record("Entity accepted") } catch { }
    await store.close()
    let normal = try await LocalLibraryStore.open(at:FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    do { _ = try await normal.migrateENEX(from:source,mapping:.init(notebookID:notebook.id)); Issue.record("Ordinary library accepted migration") } catch { }
    let normalRoot = normal.root; await normal.close(); try? FileManager.default.removeItem(at:normalRoot)
}
@Test func migrationRetainsAllRecordKindsAndSharedAttachmentBytes() async throws {
    let root = migrationRoot(); defer { try? FileManager.default.removeItem(at:root) }
    let store = try await LocalLibraryStore.openMigrationTestLibrary(at:root), notebook = try await store.createNotebook(name:"Mapped")
    func resource(_ mime:String) -> String { "<resource><data encoding='base64'>aGVsbG8=</data><mime>\(mime)</mime><width>10</width><height>20</height></resource>" }
    func media(_ mime:String) -> String { "<en-note><en-media type='\(mime)' hash='5d41402abc4b2a76b9719d911017c592'/></en-note>" }
    let source = try simpleExport([
        syntheticNote(enml:media("application/pdf"),resource:resource("application/pdf")),
        syntheticNote(enml:media("image/png"),resource:resource("image/png")),
        syntheticNote(enml:media("application/octet-stream"),resource:resource("application/octet-stream")),
        syntheticNote(),
        syntheticNote(resource:resource("image/png"))
    ]); defer { try? FileManager.default.removeItem(at:source) }
    let report = try await store.migrateENEX(from:source,mapping:.init(notebookID:notebook.id))
    #expect(report.imported == 5 && report.unresolved == 0)
    let records = try await store.snapshot().documents
    #expect(Set(records.compactMap { $0.migration?.kind.rawValue }) == Set(["pdf","image","nativeFile","richNote","composite"]))
    #expect(Set(records.map(\.id)).count == 5)
    #expect(records.flatMap { $0.migration?.resources ?? [] }.count == 4)
    #expect(records.allSatisfy { $0.aiProvider == nil && $0.extractionSummary == nil && $0.analysisPath == nil })
    await store.close()
}
@Test func migrationPreparedFileTamperingFailsWithoutPublication() async throws {
    let root = migrationRoot(); defer { try? FileManager.default.removeItem(at:root) }
    let source = try simpleExport([syntheticNote()]); defer { try? FileManager.default.removeItem(at:source) }
    let original = try Data(contentsOf:source)
    let store = try await LocalLibraryStore.openMigrationTestLibrary(at:root), notebook = try await store.createNotebook(name:"Mapped")
    do { _ = try await store.migrateENEX(from:source,mapping:.init(notebookID:notebook.id),fault:{ point in if case .prepared = point { throw MigrationInterruption.simulated } }); Issue.record("Expected prepared interruption") } catch MigrationInterruption.simulated { }
    let hash = try LocalLibraryStore.checksum(of:source)
    try Data("Changed staged source".utf8).write(to:root.appendingPathComponent("migrations/\(hash)/work/1/content.enml"))
    let resumed = try await store.resumeENEXMigration(exportSHA256:hash)
    #expect(resumed.failed == 1 && resumed.imported == 0)
    #expect(try await store.snapshot().documents.isEmpty)
    #expect(try Data(contentsOf:source) == original)
    await store.close()
}
