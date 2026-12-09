import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

private func reviewFixture(_ base:URL) async throws -> (LocalLibraryStore,DocumentMetadata,URL) {
    let root = base.appendingPathComponent("library")
    try LibraryStorageService.create(at:root,kind:.sharedProduction)
    let store = try await LocalLibraryStore.openProduction(at:root,localState:base.appendingPathComponent("device"))
    let pdf = try makePDF(["Synthetic captured document"])
    return (store,try await store.importPDF(from:pdf),pdf)
}
private func completedReview(_ store:LocalLibraryStore,id:UUID,notebook:UUID? = nil) async throws {
    let token = try await store.beginProcessing(id)
    try await store.finishProcessing(id,report:.init(readiness:.init(isAvailable:true,message:"Deterministic test; no inference"),outcome:"Synthetic completed capture",filing:.init(filename:"Suggested document.pdf",notebookID:notebook,summary:"Synthetic AI result")),token:token)
}
@Test func cleanCaptureEditorAdoptsResultsWithoutInventingADraftOrCloudWrites() async throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("CaptureEditor-\(UUID())")
    defer { try? FileManager.default.removeItem(at:base) }
    let (store,initial,pdf) = try await reviewFixture(base); defer { try? FileManager.default.removeItem(at:pdf) }
    let notebook = try await store.createNotebook(name:"Synthetic notebook")
    let editor = ReviewDraftBaseline(initial), displayed = editor.fields
    let before = try LibraryBackupService.inventory(store.root)
    try await completedReview(store,id:initial.id,notebook:notebook.id)
    let completed = try await store.document(initial.id)
    // Reproduce the old failure: comparing the open fields with the refreshed list
    // invents an edit, and strict old-revision persistence correctly refuses it.
    #expect(displayed != completed.editableFields)
    #expect(!editor.hasEdits(displayed))
    do { try await store.saveDraft(initial.id,draft:displayed,expectedRevision:initial.revision.id); Issue.record("Stale strict save was accepted") } catch LibraryError.staleRevision { }
    let refreshed = ReviewDraftBaseline(completed)
    #expect(refreshed.fields.filename == "Suggested document.pdf")
    #expect(refreshed.fields.notebookID == notebook.id)
    #expect(refreshed.fields.summary == "Synthetic AI result")
    #expect(!refreshed.hasEdits(refreshed.fields))
    #expect(completed.reviewDraft == nil)
    #expect(try LibraryBackupService.inventory(store.root) == before)
    #expect(try LocalLibraryStore.checksum(of:await store.documentURL(initial.id)) == initial.sha256)
    await store.close()
}
@Test func captureRevisionRebasePreservesRealEditsButRefusesCompetingDrafts() async throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("CaptureDraft-\(UUID())")
    defer { try? FileManager.default.removeItem(at:base) }
    let (store,initial,pdf) = try await reviewFixture(base); defer { try? FileManager.default.removeItem(at:pdf) }
    let editor = ReviewDraftBaseline(initial)
    var user = editor.fields; user.filename = "Manual choice.pdf"; user.summary = "Keep my unsaved edit"
    #expect(editor.hasEdits(user))
    let token = try await store.beginProcessing(initial.id)
    do { try await store.saveDraft(initial.id,draft:user,expectedRevision:initial.revision.id,editingBase:editor); Issue.record("Processing ownership bypassed") } catch LibraryError.invalidState { }
    try await store.finishProcessing(initial.id,report:.init(readiness:.init(isAvailable:false,message:"Synthetic completion"),outcome:"No inference"),token:token)
    try await store.saveDraft(initial.id,draft:user,expectedRevision:initial.revision.id,editingBase:editor)
    let saved = try await store.document(initial.id)
    #expect(saved.reviewDraft?.filename == "Manual choice.pdf")
    #expect(saved.reviewDraft?.summary == "Keep my unsaved edit")
    let nextEditor = ReviewDraftBaseline(saved)
    try await completedReview(store,id:initial.id)
    #expect(try await store.document(initial.id).suggested?.filename == "Suggested document.pdf")
    var userAgain = nextEditor.fields; userAgain.summary = "New local edit after processing"
    try await store.saveDraft(initial.id,draft:userAgain,expectedRevision:saved.revision.id,editingBase:nextEditor)
    let preserved = try await store.document(initial.id)
    do { try await store.saveDraft(initial.id,draft:user,expectedRevision:saved.revision.id,editingBase:nextEditor); Issue.record("Competing manual draft overwritten") } catch LibraryError.staleRevision { }
    #expect(try await store.document(initial.id).reviewDraft == preserved.reviewDraft)
    await store.close()
    let reopened = try await LocalLibraryStore.openProduction(at:base.appendingPathComponent("library"),localState:base.appendingPathComponent("device"))
    #expect(try await reopened.document(initial.id).reviewDraft?.summary == "New local edit after processing")
    #expect(try LocalLibraryStore.checksum(of:await reopened.documentURL(initial.id)) == initial.sha256)
    await reopened.close()
}
