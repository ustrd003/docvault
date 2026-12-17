import Foundation
import Testing
@testable import DocVaultServices
@Test func titleFixPreservesManualFilenameAndOriginal() async throws {
 let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
 defer { try? FileManager.default.removeItem(at:root) }
 var store=try await LocalLibraryStore.open(at:root)
 let n=try await store.createNote(title:"Untitled note",text:"")
 let original=try Data(contentsOf:await store.documentURL(n.id))
 let s=try await store.saveNote(n.id,text:"First\nSecond",expectedRevision:n.revision.id,title:"Named")
 #expect(s.reviewDraft?.filename == "Named.txt")
 var fields=s.editableFields;fields.filename="Manual.txt"
 try await store.saveDraft(n.id,draft:fields)
 let current=try await store.document(n.id)
 _ = try await store.saveNote(n.id,text:"First\nSecond",expectedRevision:current.revision.id,title:"Renamed")
 await #expect(throws:(any Error).self) { _ = try await store.saveNote(n.id,text:"wrong",expectedRevision:n.revision.id,title:"Wrong") }
 await store.close();store=try await LocalLibraryStore.open(at:root)
 #expect(try await store.document(n.id).displayTitle == "Renamed")
 #expect(try await store.document(n.id).reviewDraft?.filename == "Manual.txt")
 #expect(try await store.noteContent(n.id).text == "First\nSecond")
 #expect(try Data(contentsOf:await store.documentURL(n.id)) == original)
 await store.close()
}
