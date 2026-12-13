import Foundation
import Testing
import DocVaultCore

@Test func importContinuationUsesReconciliationInsteadOfStalePlanStatus() {
    var counts=ENEXMigrationReconciliation(exportSHA256:String(repeating:"a",count:64),total:19)
    counts.imported=19
    var entry=WizardExportReconciliation(id:UUID(),sourceName:"synthetic.enex",sourceSHA256:counts.exportSHA256,status:"complete",counts:counts,notes:[],error:nil)
    func report(_ entry:WizardExportReconciliation)->ENEXWizardReport {
        .init(planID:UUID(),libraryID:UUID(),status:"needsAttention",exports:[entry])
    }
    #expect(report(entry).continuation == .complete)
    counts.indexPending=true; entry.counts=counts
    #expect(report(entry).continuation == .indexing)
    counts.imported=18; counts.unresolved=1; entry.counts=counts
    #expect(report(entry).continuation == .interrupted)
    counts.unresolved=0; counts.failed=1; entry.counts=counts
    #expect(report(entry).continuation == .needsAttention)
    entry.error="Synthetic verification failure"
    #expect(report(entry).continuation == .needsAttention)
    entry.counts=nil; entry.error=nil
    #expect(report(entry).continuation == .needsAttention)
}
