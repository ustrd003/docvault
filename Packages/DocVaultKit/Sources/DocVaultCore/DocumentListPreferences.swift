import Foundation

public enum DocumentSortOrder:String,Codable,CaseIterable,Sendable {
    case imported="import",created,modified,documentDate="date",title="name"
    public var label:String {
        switch self {
        case .imported:"Imported · Newest first"
        case .created:"Created · Newest first"
        case .modified:"Edited · Newest first"
        case .documentDate:"Document date · Newest first"
        case .title:"Title · A to Z"
        }
    }
    public func sorted(_ records:[DocumentMetadata]) -> [DocumentMetadata] {
        // Parse preserved source dates once per record, not in every comparison.
        let dates: [UUID:Date]
        switch self {
        case .created:dates=Dictionary(uniqueKeysWithValues:records.map { ($0.id,$0.contentCreatedAt) })
        case .modified:dates=Dictionary(uniqueKeysWithValues:records.map { ($0.id,$0.contentModifiedAt) })
        default:dates=[:]
        }
        func fields(_ record:DocumentMetadata) -> FilingMetadata { record.approved ?? record.editableFields }
        return records.sorted { a,b in
            switch self {
            case .title:
                let comparison=a.displayTitle.localizedStandardCompare(b.displayTitle)
                if comparison != .orderedSame { return comparison == .orderedAscending }
            case .documentDate:
                let left=fields(a).documentDate?.value ?? fields(a).billingPeriod ?? "",right=fields(b).documentDate?.value ?? fields(b).billingPeriod ?? ""
                if left != right { return left > right }
            case .created,.modified:
                if dates[a.id] != dates[b.id] { return dates[a.id,default:.distantPast] > dates[b.id,default:.distantPast] }
            case .imported:break
            }
            if a.importedAt != b.importedAt { return a.importedAt > b.importedAt }
            return a.id.uuidString < b.id.uuidString
        }
    }
}
public struct NotebookListPreference:Codable,Equatable,Sendable {
    public var schemaVersion=1
    public var sort:DocumentSortOrder
    public var display:String
    public init(sort:DocumentSortOrder,display:String) { self.sort=sort;self.display=display }
    public var valid:Bool { schemaVersion == 1 && ["cards","compact"].contains(display) }
    public static func key(library:UUID,notebook:UUID) -> String { "workspace.notebookView."+library.uuidString+"."+notebook.uuidString }
}
