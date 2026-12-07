import Foundation

public enum FilenamePolicy {
    /// A compatibility transformation only, never a naming template.
    public static func sanitize(_ proposed: String, fileExtension: String) -> String {
        let ext = fileExtension.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        let suffix = ext.isEmpty ? "" : "." + ext
        var stem = proposed.precomposedStringWithCanonicalMapping
        if !suffix.isEmpty, stem.lowercased().hasSuffix(suffix) { stem.removeLast(suffix.count) }
        stem = String(stem.unicodeScalars.map { scalar -> Character in
            if CharacterSet.controlCharacters.contains(scalar) || "/\\:?*\"<>|".unicodeScalars.contains(scalar) { return "-" }
            return Character(String(scalar))
        })
        stem = stem.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        stem = stem.trimmingCharacters(in: CharacterSet(charactersIn: ". -"))
        if stem.isEmpty { stem = "Untitled" }
        while (stem + suffix).utf8.count > 200 { stem.removeLast() }
        return stem + suffix
    }

    public static func collisionFree(_ filename: String, existingNames: [String]) -> String {
        func key(_ value: String) -> String { value.precomposedStringWithCanonicalMapping.lowercased() }
        let existing = Set(existingNames.map(key))
        guard existing.contains(key(filename)) else { return filename }
        let stem = (filename as NSString).deletingPathExtension
        let ext = (filename as NSString).pathExtension
        var number = 2
        while true {
            let suffix = " (\(number))" + (ext.isEmpty ? "" : "." + ext)
            var shortenedStem = stem
            while (shortenedStem + suffix).utf8.count > 200 { shortenedStem.removeLast() }
            let candidate = shortenedStem + suffix
            if !existing.contains(key(candidate)) { return candidate }
            number += 1
        }
    }
}
