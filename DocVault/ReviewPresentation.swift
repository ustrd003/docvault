import SwiftUI
import DocVaultCore

/// Display transformations only. Stored filenames, date values and precision are never changed.
enum WorkspacePresentation {
    static func filename(_ value: String, hidePDFExtension: Bool) -> String {
        hidePDFExtension && (value as NSString).pathExtension.lowercased() == "pdf" ? (value as NSString).deletingPathExtension : value
    }
    static func secondaryTitle(_ title: String?, filename: String) -> String? {
        guard let title, !title.isEmpty else { return nil }
        func words(_ value: String) -> [String] {
            value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        }
        let name = words((filename as NSString).deletingPathExtension), other = words(title)
        // Generic/subset titles add no information to an already descriptive filename.
        return !other.isEmpty && other.allSatisfy(name.contains) ? nil : title
    }
    static func date(_ value: DocumentDate, locale: Locale = .current) -> String {
        guard value.isValid else { return value.value }
        if value.precision == .year { return value.value }
        let parts = value.value.split(separator: "-").compactMap { Int($0) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        // Day 1 is an internal formatting anchor for month-only values, never shown or persisted.
        guard let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: value.precision == .day ? parts[2] : 1)) else { return value.value }
        let formatter = DateFormatter()
        formatter.locale = locale; formatter.calendar = calendar; formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(value.precision == .month ? "yMMMM" : "yMMMd")
        return formatter.string(from: date)
    }
    static func date(for fields: FilingMetadata, locale: Locale = .current) -> String? {
        if let period = fields.billingPeriod { return date(.init(value: period, precision: .month), locale: locale) }
        return fields.documentDate.map { date($0, locale: locale) }
    }
}

/// One editable collection of tags; existing spelling, order and duplicates remain intact.
struct TagChipControl: View {
    @Binding var tags: [String]
    var editable = true
    var catalog: TagCatalog? = nil
    @State private var entry = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tags").font(.caption.weight(.medium)).foregroundStyle(Color(nsColor: .labelColor))
            TagFlowLayout {
                ForEach(Array(tags.enumerated()), id: \.offset) { index, tag in
                    HStack(spacing: 6) {
                        Text(tag.isEmpty ? "Empty tag" : tag).font(.callout).lineLimit(2)
                        if editable, let catalog {
                            Image(systemName: catalog.resolve(tag) == nil ? "sparkles" : "tag.fill").font(.caption).help(catalog.resolve(tag) == nil ? "Proposed new tag — created only with explicit approval" : "Existing library tag")
                        }
                        if editable {
                            Button { remove(index) } label: { Image(systemName: "xmark").font(.caption.weight(.semibold)).frame(width: 20, height: 20).contentShape(Rectangle()) }
                                .buttonStyle(.plain).accessibilityLabel("Remove tag \(tag)").accessibilityIdentifier("removeTag-\(index)")
                                .help("Remove \(tag)").onKeyPress(.delete) { remove(index); return .handled }
                        }
                    }.padding(.horizontal, 9).padding(.vertical, 4)
                        .foregroundStyle(Color(nsColor: .labelColor)).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor), lineWidth: 1))
                }
            }
            if editable {
                HStack(spacing: 6) {
                    TagEntryField(text: $entry, add: add, removeLast: {
                        guard !tags.isEmpty else { return }
                        tags.removeLast()
                    }).frame(height: 26)
                        .help("Return adds a tag. Backspace in an empty field removes the last tag.")
                    Button { add() } label: { Image(systemName: "plus").frame(width: 22, height: 22) }
                        .accessibilityLabel("Add tag").accessibilityIdentifier("addTag").help("Add tag (Return)")
                        .disabled(entry.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let catalog, !entry.isEmpty {
                    ForEach(Array(catalog.active.filter { TagCatalog.key($0.name).contains(TagCatalog.key(entry)) }.prefix(8))) { tag in
                        Button(tag.name + (catalog.ambiguous(tag.id) ? " · " + String(tag.id.uuidString.prefix(8)) : "")) { tags.append(tag.name); entry = "" }.buttonStyle(.link)
                    }
                }
                if let catalog, tags.contains(where: { catalog.resolve($0) == nil }) {
                    Text("New tags are proposals until Approve & Save, or create them in Manage Tags.").font(.caption)
                }
            } else if tags.isEmpty { Text("No tags").font(.callout) }
        }
    }
    private func add() {
        let value = entry.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        tags.append(value); entry = ""
    }
    private func remove(_ index: Int) { if tags.indices.contains(index) { tags.remove(at: index) } }
}

// NSTextField owns text-editing commands on macOS. Handle empty Backspace in its delegate
// rather than a SwiftUI key handler, so ordinary deletion inside a tag keeps native behavior.
private struct TagEntryField: NSViewRepresentable {
    @Binding var text: String
    let add: () -> Void
    let removeLast: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: text)
        field.placeholderString = "Add a tag"
        field.isBezeled = true; field.bezelStyle = .roundedBezel
        field.font = .preferredFont(forTextStyle: .body)
        field.setAccessibilityLabel("New tag"); field.setAccessibilityIdentifier("newTagEntry")
        field.delegate = context.coordinator
        field.isEnabled = context.environment.isEnabled
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return field
    }
    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        field.isEnabled = context.environment.isEnabled
        if field.stringValue != text { field.stringValue = text }
    }
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: TagEntryField
        init(_ parent: TagEntryField) { self.parent = parent }
        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField, field.isEnabled { parent.text = field.stringValue }
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            guard control.isEnabled else { return false }
            if command == #selector(NSResponder.insertNewline(_:)) { parent.add(); return true }
            if command == #selector(NSResponder.deleteBackward(_:)), control.stringValue.isEmpty {
                parent.removeLast(); return true
            }
            return false
        }
    }
}

private struct TagFlowLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? 300).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, rect) in arrange(subviews, width: bounds.width).frames.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY), proposal: ProposedViewSize(rect.size))
        }
    }
    private func arrange(_ subviews: Subviews, width: CGFloat) -> (size: CGSize, frames: [CGRect]) {
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        var frames: [CGRect] = []
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: max(1, width), height: nil))
            if x > 0 && x + size.width > width { x = 0; y += rowHeight + 6; rowHeight = 0 }
            frames.append(CGRect(x: x, y: y, width: min(width, size.width), height: size.height))
            x += size.width + 6; rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: width, height: y + rowHeight), frames)
    }
}
