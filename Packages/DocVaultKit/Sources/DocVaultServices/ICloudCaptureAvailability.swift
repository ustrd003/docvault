import Foundation

/// Evaluated before byte reads; an unavailable or stale cloud item is waiting, never an import failure.
enum CaptureAvailability: Sendable, Equatable {
    case ready
    case waiting(String, requestDownload: Bool)
}
protocol CaptureAvailabilityChecking: Sendable {
    func inspect(_ url: URL) throws -> CaptureAvailability
    func requestDownload(_ url: URL) throws
}
struct ICloudCaptureAvailability: CaptureAvailabilityChecking {
    static func logicalPDFName(_ url: URL) -> String? {
        let name = url.lastPathComponent, lower = name.lowercased()
        if name.hasPrefix("."), lower.hasSuffix(".pdf.icloud") { return String(name.dropFirst().dropLast(7)) }
        guard !name.hasPrefix("."), url.pathExtension.lowercased() == "pdf" else { return nil }
        return name
    }
    func inspect(_ url: URL) throws -> CaptureAvailability {
        var fresh = url; fresh.removeAllCachedResourceValues()
        let v = try fresh.resourceValues(forKeys:[.isUbiquitousItemKey,.ubiquitousItemDownloadingStatusKey,.ubiquitousItemIsDownloadingKey,.ubiquitousItemIsUploadingKey,.ubiquitousItemIsUploadedKey,.ubiquitousItemHasUnresolvedConflictsKey,.ubiquitousItemDownloadingErrorKey,.ubiquitousItemUploadingErrorKey,.ubiquitousItemIsExcludedFromSyncKey])
        let legacy = url.lastPathComponent.hasPrefix(".") && url.lastPathComponent.lowercased().hasSuffix(".pdf.icloud")
        guard v.isUbiquitousItem == true || legacy else { return .ready }
        return Self.evaluate(placeholder:legacy,current:v.ubiquitousItemDownloadingStatus == .current,downloading:v.ubiquitousItemIsDownloading == true,uploading:v.ubiquitousItemIsUploading == true,uploaded:v.ubiquitousItemIsUploaded,conflict:v.ubiquitousItemHasUnresolvedConflicts == true,excluded:v.ubiquitousItemIsExcludedFromSync == true,transferError:v.ubiquitousItemDownloadingError != nil || v.ubiquitousItemUploadingError != nil)
    }
    static func evaluate(placeholder:Bool,current:Bool,downloading:Bool,uploading:Bool,uploaded:Bool?,conflict:Bool,excluded:Bool,transferError:Bool) -> CaptureAvailability {
        if conflict { return .waiting("iCloud has conflicting versions. Resolve the conflict in Files/Finder; no version was imported.",requestDownload:false) }
        if excluded { return .waiting("This item is excluded from iCloud synchronization. Check Files/Finder; no import was attempted.",requestDownload:false) }
        if transferError { return .waiting("iCloud reports a transfer error. Check connectivity and account/shared-folder access; capture will retry.",requestDownload:!downloading) }
        if downloading { return .waiting("Downloading from iCloud; waiting for the current complete local PDF.",requestDownload:false) }
        if placeholder || !current { return .waiting("Waiting for the current iCloud version to download. Stale local bytes are not imported.",requestDownload:true) }
        if uploading || uploaded == false { return .waiting("Waiting for iCloud synchronization to finish before checking file stability.",requestDownload:false) }
        return .ready
    }
    func requestDownload(_ url: URL) throws {
        let logical = Self.logicalPDFName(url).map { url.deletingLastPathComponent().appendingPathComponent($0) } ?? url
        try FileManager.default.startDownloadingUbiquitousItem(at:logical)
    }
}
private struct CaptureAvailabilityPending: Error {}
extension CaptureAvailability {
    func requireReady() throws { guard self == .ready else { throw CaptureAvailabilityPending() } }
}
