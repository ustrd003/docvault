import Foundation
import Testing
@testable import DocVaultServices

@Test func checkpointRecoveryRequiresVerifiedAncestorAndRejectsDivergence() throws {
    let library=UUID(),session=UUID(),export=String(repeating:"a",count:64)
    let path="migrations/\(export)/sessions/\(session)/checkpoint.json"
    func data(_ revision:Int)throws->Data { try JSONSerialization.data(withJSONObject:["schemaVersion":1,"libraryID":library.uuidString,"exportSHA256":export,"sessionID":session.uuidString,"revision":revision,"parsed":true,"entries":[]],options:.sortedKeys) }
    let a=try data(2), b=try data(3), c=try data(4)
    func receipt(_ d:Data,_ parent:String)->CheckpointConflictRecovery.Receipt {
        .init(schemaVersion:1,id:UUID(),device:UUID(),path:path,parent:parent,sha256:CheckpointConflictRecovery.hash(d),data:d)
    }
    let ra=receipt(a,"missing"), rb=receipt(b,ra.sha256), rc=receipt(c,rb.sha256)
    try CheckpointConflictRecovery.prove(current:c,older:[a,b],path:path,receipts:[ra,rb,rc])
    try CheckpointConflictRecovery.prove(current:c,older:[c],path:path,receipts:[ra,rb,rc])
    #expect(throws:(any Error).self) { try CheckpointConflictRecovery.prove(current:b,older:[a],path:path,receipts:[ra,rb,rc]) }
    #expect(throws:(any Error).self) { try CheckpointConflictRecovery.prove(current:c,older:[a],path:path,receipts:[ra,rc]) }
    let branch=receipt(try data(5),ra.sha256)
    #expect(throws:(any Error).self) { try CheckpointConflictRecovery.prove(current:c,older:[a],path:path,receipts:[ra,rb,rc,branch]) }
    var corrupt=rb;corrupt.data=a
    #expect(throws:(any Error).self) { try CheckpointConflictRecovery.prove(current:c,older:[a],path:path,receipts:[ra,corrupt,rc]) }
    #expect(throws:(any Error).self) { try CheckpointConflictRecovery.prove(current:c,older:[a],path:"migrations/\(export)/checkpoint.json",receipts:[ra,rb,rc]) }
}
