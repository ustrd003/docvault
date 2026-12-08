import Foundation
import CSQLite

/// Disposable, actor-confined derived data. JSON, original files and note revisions remain authoritative.
final class LocalSearchIndex {
    private var db: OpaquePointer?
    private let transient = unsafeBitCast(-1,to:sqlite3_destructor_type.self)
    private(set) var revisions: [String:String] = [:]
    init(url:URL) throws {
        guard sqlite3_open_v2(url.path,&db,SQLITE_OPEN_CREATE|SQLITE_OPEN_READWRITE|SQLITE_OPEN_FULLMUTEX,nil) == SQLITE_OK else { throw error() }
        try execute("CREATE VIRTUAL TABLE IF NOT EXISTS documents USING fts5(id UNINDEXED, revision UNINDEXED, body, tokenize='unicode61 remove_diacritics 2')")
        let statement = try prepare("SELECT id, revision FROM documents"); defer { sqlite3_finalize(statement) }
        while sqlite3_step(statement) == SQLITE_ROW { revisions[String(cString:sqlite3_column_text(statement,0))] = String(cString:sqlite3_column_text(statement,1)) }
    }
    deinit { sqlite3_close(db) }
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
