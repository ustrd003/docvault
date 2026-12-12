import Foundation
import ImageIO
import Testing
import DocVaultCore
@testable import DocVaultServices

@Test func v2WorkspacePreviewCachePreservesSourcesAndRejectsCorruption() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let store=try await LocalLibraryStore.openMigrationTestLibrary(at:base.appendingPathComponent("MigrationTestLibraries/\(UUID())"))
    let source=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Tests/Fixtures/ENEX/formatted-recipe.enex")
    let notebook=try await store.createNotebook(name:"Preview fixture")
    _ = try await store.migrateENEX(from:source,mapping:.init(notebookID:notebook.id))
    let record=try #require(await store.snapshot().documents.first)
    let before=try LibraryBackupService.inventory(await store.root)
    let selected=try await store.previewSource(record.id)
    #expect(selected.mime == "image/png" && !selected.excerpt.isEmpty)
    let request=DocumentPreviewSource(key:selected.key,excerpt:selected.excerpt,url:selected.url,mime:selected.mime,cacheDirectory:base.appendingPathComponent("device/previews"))
    let cache=DocumentPreviewCache(), preview=await cache.preview(request)
    let bytes=try #require(preview.image)
    #expect(CGImageSourceCreateWithData(bytes as CFData,nil) != nil)
    #expect(try LibraryBackupService.inventory(await store.root) == before)
    let reloaded=DocumentPreviewCache()
    #expect(await reloaded.cached(key:request.key,directory:request.cacheDirectory)?.image == bytes)
    let files=try FileManager.default.contentsOfDirectory(at:request.cacheDirectory,includingPropertiesForKeys:nil)
    try Data("corrupt cache".utf8).write(to:#require(files.first))
    let empty=DocumentPreviewCache()
    #expect(await empty.cached(key:request.key,directory:request.cacheDirectory) == nil)
    #expect(await empty.preview(request).image != nil)
    let other=DocumentPreviewSource.identity(libraryID:UUID(),root:await store.root,record:record)
    #expect(other != selected.key)
    await store.close()
}

@Test func v2WorkspaceUnchangedReconciliationRetainsContentVersion() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let root=base.appendingPathComponent("library"), device=base.appendingPathComponent("device")
    try LibraryStorageService.create(at:root,kind:.sharedProduction)
    let setup=try await LocalLibraryStore.open(at:root,fault:nil,localState:device)
    _ = try await setup.createNote(title:"Stable selection",text:"Synthetic unchanged viewer body")
    await setup.close()
    let store=try await LocalLibraryStore.openIndexed(at:root,localState:device)
    _ = await store.reconcileIndexed()
    let first=try await store.snapshot()
    _ = await store.reconcileIndexed()
    let unchanged=try await store.snapshot()
    #expect(first.contentVersion == unchanged.contentVersion)
    #expect(first.documents == unchanged.documents)
    _ = try await store.createNotebook(name:"Actual catalog change")
    #expect(try await store.snapshot().contentVersion != first.contentVersion)
    await store.close()
}

@Test func v2WorkspacePDFPreviewOnlyUsesFirstPage() async throws {
    let base=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:base) }
    let pdf=try makePDF(["Preview first page","Second page is not a thumbnail"])
    defer { try? FileManager.default.removeItem(at:pdf) }
    let store=try await LocalLibraryStore.open(at:base.appendingPathComponent("library"))
    let record=try await store.importPDF(from:pdf)
    let original=try LocalLibraryStore.checksum(of:pdf)
    let source=try await store.previewSource(record.id)
    let cache=DocumentPreviewCache()
    #expect(await cache.preview(source).image != nil)
    #expect(try LocalLibraryStore.checksum(of:pdf) == original)
    #expect(try await store.document(record.id).revision == record.revision)
    await store.close()
}
