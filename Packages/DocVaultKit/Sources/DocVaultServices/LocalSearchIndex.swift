import Foundation
import CSQLite
import DocVaultCore

/// Disposable, actor-confined derived data. JSON, original files and note revisions remain authoritative.
final class LocalSearchIndex {
    private var db: OpaquePointer?
    private let transient = unsafeBitCast(-1,to:sqlite3_destructor_type.self)
    private(set) var revisions: [String:String] = [:]
    private(set) var sourceHeaders:[String:BackgroundSourceHeader]=[:]
    init(url:URL) throws {
        guard sqlite3_open_v2(url.path,&db,SQLITE_OPEN_CREATE|SQLITE_OPEN_READWRITE|SQLITE_OPEN_FULLMUTEX,nil) == SQLITE_OK else { throw error() }
        try execute("PRAGMA journal_mode=WAL")
        try execute("CREATE TABLE IF NOT EXISTS library_state (id INTEGER PRIMARY KEY, payload BLOB NOT NULL, checksum TEXT NOT NULL)")
        try execute("CREATE TABLE IF NOT EXISTS cached_records (id TEXT PRIMARY KEY, revision TEXT NOT NULL, payload BLOB NOT NULL, checksum TEXT NOT NULL, stamp TEXT NOT NULL)")
        try execute("CREATE VIRTUAL TABLE IF NOT EXISTS documents USING fts5(id UNINDEXED, revision UNINDEXED, body, tokenize='unicode61 remove_diacritics 2')")
        try execute("CREATE TABLE IF NOT EXISTS background_text (key TEXT PRIMARY KEY, payload BLOB NOT NULL, checksum TEXT NOT NULL, revision TEXT NOT NULL, state TEXT NOT NULL, total INTEGER NOT NULL, processed INTEGER NOT NULL)")
        try execute("CREATE TABLE IF NOT EXISTS background_worker (binding TEXT PRIMARY KEY, paused INTEGER NOT NULL)")
        let sources=try prepare("SELECT key,revision,state,total,processed FROM background_text")
        while sqlite3_step(sources) == SQLITE_ROW {
            sourceHeaders[String(cString:sqlite3_column_text(sources,0))] = .init(revision:String(cString:sqlite3_column_text(sources,1)),state:String(cString:sqlite3_column_text(sources,2)),total:Int(sqlite3_column_int(sources,3)),processed:Int(sqlite3_column_int(sources,4)))
        }
        sqlite3_finalize(sources)
        let statement = try prepare("SELECT id, revision FROM documents"); defer { sqlite3_finalize(statement) }
        while sqlite3_step(statement) == SQLITE_ROW { revisions[String(cString:sqlite3_column_text(statement,0))] = String(cString:sqlite3_column_text(statement,1)) }
    }
    deinit { sqlite3_close(db) }
    private(set) var cachedRevisions:[String:String] = [:]
    private func error() -> NSError { NSError(domain:"DocVault.Search",code:1,userInfo:[NSLocalizedDescriptionKey:"Local search index is unavailable. Rebuild it from Library Tools; original documents remain unchanged."]) }
    private func prepare(_ sql:String) throws -> OpaquePointer {
        var statement:OpaquePointer?; guard sqlite3_prepare_v2(db,sql,-1,&statement,nil) == SQLITE_OK, let statement else { throw error() }; return statement
    }
    private func execute(_ sql:String) throws { guard sqlite3_exec(db,sql,nil,nil,nil) == SQLITE_OK else { throw error() } }
    func upsert(id:String,revision:String,body:String) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            try removeRow(id)
            let s = try prepare("INSERT INTO documents(id,revision,body) VALUES(?,?,?)"); defer { sqlite3_finalize(s) }
            sqlite3_bind_text(s,1,id,-1,transient); sqlite3_bind_text(s,2,revision,-1,transient); sqlite3_bind_text(s,3,body,-1,transient)
            guard sqlite3_step(s) == SQLITE_DONE else { throw error() }; try execute("COMMIT"); revisions[id] = revision
        } catch { try? execute("ROLLBACK"); throw error }
    }
    private func removeRow(_ id:String) throws {
        let s = try prepare("DELETE FROM documents WHERE id=?"); defer { sqlite3_finalize(s) }; sqlite3_bind_text(s,1,id,-1,transient)
        guard sqlite3_step(s) == SQLITE_DONE else { throw error() }
    }
    func remove(_ id:String) throws { try removeRow(id); revisions[id] = nil }
    func search(_ query:String) throws -> Set<UUID> {
        guard query.count <= 4096 else { throw error() }
        let terms = query.components(separatedBy:CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        guard !terms.isEmpty else { return [] }
        let literal = terms.map { "\""+$0.replacingOccurrences(of:"\"",with:"\"\"")+"\"*" }.joined(separator:" AND ")
        let s = try prepare("SELECT id FROM documents WHERE documents MATCH ? ORDER BY rank"); defer { sqlite3_finalize(s) }
        sqlite3_bind_text(s,1,literal,-1,transient)
        var result:Set<UUID> = []; var step = sqlite3_step(s)
        while step == SQLITE_ROW { if let id = UUID(uuidString:String(cString:sqlite3_column_text(s,0))) { result.insert(id) }; step = sqlite3_step(s) }
        guard step == SQLITE_DONE else { throw error() }; return result
    }
}


struct CachedLibraryHeader:Codable {
    var schemaVersion=1
    let libraryID:UUID, root:String
    let notebooks:NotebookCatalog, tags:TagCatalog
    let sharedTrash:DocumentTrashCatalog?, privateTrash:DocumentTrashCatalog?
    let warnings:[String]
    let notebookCounts:[UUID:Int], tagCounts:[UUID:Int], groupCounts:[UUID:Int]
}
struct CachedLibraryContents {
    let header:CachedLibraryHeader
    let records:[UUID:DocumentMetadata], stamps:[UUID:String]
}
extension LocalSearchIndex {
    private func columnData(_ statement:OpaquePointer,_ column:Int32) -> Data {
        guard let pointer=sqlite3_column_blob(statement,column) else { return Data() }
        return Data(bytes:pointer,count:Int(sqlite3_column_bytes(statement,column)))
    }
    func loadLibrary(id:UUID,root:String) throws -> CachedLibraryContents? {
        let state=try prepare("SELECT payload,checksum FROM library_state WHERE id=1"); defer { sqlite3_finalize(state) }
        guard sqlite3_step(state) == SQLITE_ROW else { return nil }
        let data=columnData(state,0)
        guard ProductionLibraryFiles.hash(data) == String(cString:sqlite3_column_text(state,1)) else { throw LibraryError.integrityFailure }
        let decoder=JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let header=try decoder.decode(CachedLibraryHeader.self,from:data)
        guard header.schemaVersion == 1, header.libraryID == id, header.root == root else {
            try execute("BEGIN IMMEDIATE")
            do { try execute("DELETE FROM cached_records; DELETE FROM library_state; DELETE FROM documents"); try execute("COMMIT") }
            catch { try? execute("ROLLBACK"); throw error }
            cachedRevisions=[:]; revisions=[:]; return nil
        }
        try header.notebooks.validate(); try header.tags.validate()
        try header.sharedTrash?.validate(for:id); try header.privateTrash?.validate(for:id)
        let rows=try prepare("SELECT id,revision,payload,checksum,stamp FROM cached_records"); defer { sqlite3_finalize(rows) }
        var records:[UUID:DocumentMetadata]=[:], stamps:[UUID:String]=[:], keys:[String:String]=[:]
        while sqlite3_step(rows) == SQLITE_ROW {
            let bytes=columnData(rows,2)
            guard ProductionLibraryFiles.hash(bytes) == String(cString:sqlite3_column_text(rows,3)) else { throw LibraryError.integrityFailure }
            let record=try MetadataCodec.decode(bytes), key=String(cString:sqlite3_column_text(rows,0))
            guard key == record.id.uuidString else { throw LibraryError.integrityFailure }
            records[record.id]=record; stamps[record.id]=String(cString:sqlite3_column_text(rows,4)); keys[key]=String(cString:sqlite3_column_text(rows,1))
        }
        cachedRevisions=keys
        return .init(header:header,records:records,stamps:stamps)
    }
    func saveLibrary(_ header:CachedLibraryHeader,records:[UUID:DocumentMetadata],stamps:[UUID:String]) throws {
        let encoder=JSONEncoder(); encoder.dateEncodingStrategy = .iso8601; encoder.outputFormatting = [.sortedKeys]
        let data=try encoder.encode(header)
        var next=cachedRevisions
        try execute("BEGIN IMMEDIATE")
        do {
            let state=try prepare("INSERT OR REPLACE INTO library_state VALUES(1,?,?)"); defer { sqlite3_finalize(state) }
            data.withUnsafeBytes { _ = sqlite3_bind_blob(state,1,$0.baseAddress,Int32($0.count),transient) }
            sqlite3_bind_text(state,2,ProductionLibraryFiles.hash(data),-1,transient)
            guard sqlite3_step(state) == SQLITE_DONE else { throw error() }
            let row=try prepare("INSERT OR REPLACE INTO cached_records VALUES(?,?,?,?,?)"); defer { sqlite3_finalize(row) }
            for record in records.values {
                let id=record.id.uuidString, stamp=stamps[record.id] ?? ""
                let key=record.revision.id.uuidString+record.status.rawValue+stamp
                guard next[id] != key else { continue }
                let bytes=try MetadataCodec.encode(record)
                sqlite3_reset(row); sqlite3_clear_bindings(row)
                sqlite3_bind_text(row,1,id,-1,transient); sqlite3_bind_text(row,2,key,-1,transient)
                bytes.withUnsafeBytes { _ = sqlite3_bind_blob(row,3,$0.baseAddress,Int32($0.count),transient) }
                sqlite3_bind_text(row,4,ProductionLibraryFiles.hash(bytes),-1,transient); sqlite3_bind_text(row,5,stamp,-1,transient)
                guard sqlite3_step(row) == SQLITE_DONE else { throw error() }; next[id]=key
            }
            for id in Set(next.keys).subtracting(records.keys.map(\.uuidString)) {
                let remove=try prepare("DELETE FROM cached_records WHERE id=?"); defer { sqlite3_finalize(remove) }
                sqlite3_bind_text(remove,1,id,-1,transient); guard sqlite3_step(remove) == SQLITE_DONE else { throw error() }; next[id]=nil
            }
            try execute("COMMIT"); cachedRevisions=next
        } catch { try? execute("ROLLBACK"); throw error }
    }
}

struct BackgroundSourceHeader {
    let revision:String,state:String
    let total:Int,processed:Int
}
extension LocalSearchIndex {
    func clearSearchDocuments() throws { try execute("DELETE FROM documents");revisions.removeAll() }
    func backgroundPaused(_ binding:String) throws -> Bool {
        let s=try prepare("SELECT paused FROM background_worker WHERE binding=?");defer { sqlite3_finalize(s) }
        sqlite3_bind_text(s,1,binding,-1,transient)
        return sqlite3_step(s) != SQLITE_ROW || sqlite3_column_int(s,0) != 0
    }
    func setBackgroundPaused(_ paused:Bool,binding:String) throws {
        let s=try prepare("INSERT OR REPLACE INTO background_worker(binding,paused) VALUES(?,?)");defer { sqlite3_finalize(s) }
        sqlite3_bind_text(s,1,binding,-1,transient);sqlite3_bind_int(s,2,paused ? 1 : 0)
        guard sqlite3_step(s) == SQLITE_DONE else { throw error() }
    }
    func backgroundArtifact(_ key:String) throws -> BackgroundTextArtifact? {
        let s=try prepare("SELECT payload,checksum FROM background_text WHERE key=?");defer { sqlite3_finalize(s) }
        sqlite3_bind_text(s,1,key,-1,transient);guard sqlite3_step(s) == SQLITE_ROW else { return nil }
        let bytes=columnData(s,0)
        guard bytes.count <= 20_000_000,ProductionLibraryFiles.hash(bytes) == String(cString:sqlite3_column_text(s,1)) else { throw LibraryError.integrityFailure }
        let value=try JSONDecoder().decode(BackgroundTextArtifact.self,from:bytes)
        guard value.schemaVersion == 1,value.key == key,(0...256).contains(value.totalPages),value.pages.count <= value.totalPages,
              Set(value.pages.map(\.number)).count == value.pages.count,value.pages.allSatisfy({ $0.number > 0 && $0.number <= value.totalPages }) else { throw LibraryError.integrityFailure }
        return value
    }
    func saveBackgroundArtifact(_ value:BackgroundTextArtifact) throws {
        let bytes=try JSONEncoder().encode(value)
        guard bytes.count <= 20_000_000 else { throw LibraryError.invalidState }
        let s=try prepare("INSERT OR REPLACE INTO background_text(key,payload,checksum,revision,state,total,processed) VALUES(?,?,?,?,?,?,?)");defer { sqlite3_finalize(s) }
        sqlite3_bind_text(s,1,value.key,-1,transient)
        _ = bytes.withUnsafeBytes { sqlite3_bind_blob(s,2,$0.baseAddress,Int32(bytes.count),transient) }
        sqlite3_bind_text(s,3,ProductionLibraryFiles.hash(bytes),-1,transient);sqlite3_bind_text(s,4,value.revision,-1,transient)
        sqlite3_bind_text(s,5,value.state,-1,transient);sqlite3_bind_int(s,6,Int32(value.totalPages));sqlite3_bind_int(s,7,Int32(value.pages.count))
        guard sqlite3_step(s) == SQLITE_DONE else { throw error() }
        sourceHeaders[value.key] = .init(revision:value.revision,state:value.state,total:value.totalPages,processed:value.pages.count)
    }
    func removeBackgroundArtifact(_ key:String) throws {
        let s=try prepare("DELETE FROM background_text WHERE key=?");defer { sqlite3_finalize(s) };sqlite3_bind_text(s,1,key,-1,transient)
        guard sqlite3_step(s) == SQLITE_DONE else { throw error() };sourceHeaders[key]=nil
    }
}
