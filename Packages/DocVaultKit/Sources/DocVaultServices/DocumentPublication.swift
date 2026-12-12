import Foundation
import DocVaultCore

/// Checksums, not filesystem event ordering, define completeness on another device.
enum DocumentPublication {
    static func inventory(_ folder:URL) throws -> [LibraryBackupFile] {
        try LibraryBackupService.files(in:folder,requireCurrent:true).filter { !["metadata.json","publication.json"].contains(try ProductionLibraryFiles.relativePath($0,under:folder)) }.map {
            .init(path:try ProductionLibraryFiles.relativePath($0,under:folder),sha256:try LocalLibraryStore.checksum(of:$0),bytes:Int64(try $0.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? -1))
        }
    }
    static func verify(_ record:DocumentMetadata,folder:URL,libraryID:UUID) throws {
        guard let reference = record.publication else { return } // Legacy and migrated packages.
        guard [2,3].contains(record.schemaVersion), record.status == .approved else { throw LibraryError.integrityFailure }
        let url = try ProductionLibraryFiles.safe("publication.json",under:folder)
        try ProductionLibraryFiles.available(url,current:false)
        let bytes = try Data(contentsOf:url)
        guard ProductionLibraryFiles.hash(bytes) == reference.sha256 else { throw LibraryError.integrityFailure }
        let manifest = try JSONDecoder().decode(DocumentPublicationManifest.self,from:bytes)
        guard manifest.schemaVersion == 1, manifest.id == reference.id, manifest.libraryID == libraryID,
              manifest.documentID == record.id, Set(manifest.files.map(\.path)).count == manifest.files.count,
              !manifest.files.contains(where:{ ["metadata.json","publication.json"].contains($0.path) }) else { throw LibraryError.integrityFailure }
        let files = Dictionary(uniqueKeysWithValues:manifest.files.map { ($0.path,$0) })
        guard files[record.storedFilePath]?.sha256 == record.sha256, files[record.storedFilePath]?.bytes == record.fileSize,
              files["approval.json"] != nil else { throw LibraryError.integrityFailure }
        for file in manifest.files {
            let item = try ProductionLibraryFiles.safe(file.path,under:folder)
            try ProductionLibraryFiles.available(item,current:false)
            guard try LocalLibraryStore.checksum(of:item) == file.sha256, Int64(try item.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? -1) == file.bytes else { throw LibraryError.integrityFailure }
        }
        let approval = try MetadataCodec.decode(Data(contentsOf:ProductionLibraryFiles.safe("approval.json",under:folder)))
        guard approval.id == record.id, approval.sha256 == record.sha256, approval.status == .approved,
              approval.extractedTextPath == record.extractedTextPath, approval.extractedTextSHA256 == record.extractedTextSHA256,
              approval.analysisPath == record.analysisPath, approval.analysisSHA256 == record.analysisSHA256 else { throw LibraryError.integrityFailure }
    }
}
