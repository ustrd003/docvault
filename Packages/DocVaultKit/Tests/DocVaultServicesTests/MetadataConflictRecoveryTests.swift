import Foundation
import Testing
import DocVaultCore
@testable import DocVaultServices

private func ancestorFixture() throws -> ([Data],[LibraryRevisionCopy],String,UUID) {
    var record = DocumentMetadata(id:UUID(),originalFilename:"Synthetic.pdf",sourceFormat:"pdf",fileSize:1,sha256:String(repeating:"a",count:64),importSource:"Synthetic")
    record.reviewDraft = .init(filename:"Preserved.pdf",summary:"Manual draft")
    let path = "staging/\(record.id)/metadata.json", device = UUID()
    var data:[Data] = [], receipts:[LibraryRevisionCopy] = []
    for _ in 0..<4 {
        let bytes = try MetadataCodec.encode(record)
        receipts.append(.init(id:UUID(),device:device,path:path,parent:data.last.map(ProductionLibraryFiles.hash) ?? "missing",sha256:ProductionLibraryFiles.hash(bytes),data:bytes))
        data.append(bytes); record.status = .processing; record.recordRevision()
    }
    return (data,receipts,path,record.id)
}
@Test func metadataRecoveryProvesExactOlderAncestorsWithoutChangingPayloads() throws {
    let (data,receipts,path,id) = try ancestorFixture()
    let originals = data
    try ProductionLibraryFiles.proveAncestors(current:data[3],conflicts:[data[1],data[2]],receipts:receipts,path:path,documentID:id)
    #expect(data == originals)
    #expect(try MetadataCodec.decode(data[3]).reviewDraft?.summary == "Manual draft")
    #expect(throws:LibraryStorageError.self) { try ProductionLibraryFiles.proveAncestors(current:data[3],conflicts:[data[3]],receipts:receipts,path:path,documentID:id) }
}
@Test func metadataRecoveryRejectsDivergenceMissingHistoryAndUnreceiptedChanges() throws {
    let (data,receipts,path,id) = try ancestorFixture()
    var competing = try MetadataCodec.decode(data[1]); competing.reviewDraft?.summary = "Independent manual edit"; competing.recordRevision()
    let bytes = try MetadataCodec.encode(competing)
    let fork = LibraryRevisionCopy(id:UUID(),device:UUID(),path:path,parent:ProductionLibraryFiles.hash(data[1]),sha256:ProductionLibraryFiles.hash(bytes),data:bytes)
    #expect(throws:LibraryStorageError.self) { try ProductionLibraryFiles.proveAncestors(current:data[3],conflicts:[bytes],receipts:receipts+[fork],path:path,documentID:id) }
    #expect(throws:LibraryStorageError.self) { try ProductionLibraryFiles.proveAncestors(current:data[3],conflicts:[data[1]],receipts:[receipts[0],receipts[1],receipts[3]],path:path,documentID:id) }
    #expect(throws:LibraryStorageError.self) { try ProductionLibraryFiles.proveAncestors(current:bytes,conflicts:[data[1]],receipts:receipts,path:path,documentID:id) }
}
