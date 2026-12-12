import Foundation
public enum HTMLTitleParser {
    public static func title(in html: String) -> String? {
        guard html.utf8.count <= 262_144 else { return nil }
        func replacing(_ pattern: String, in value: String) -> String {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return value }
            return regex.stringByReplacingMatches(in: value, range: NSRange(value.startIndex..., in: value), withTemplate: " ")
        }
        var head = replacing("<!--.*?(?:-->|$)", in: html)
        head = replacing("<(script|style)\\b[^>]*>.*?(?:</\\1\\s*>|$)", in: head)
        if let boundary = head.range(of: "</head\\s*>|<body\\b", options: [.regularExpression, .caseInsensitive]) {
            head = String(head[..<boundary.lowerBound])
        }
        guard let regex = try? NSRegularExpression(pattern: "<title\\b[^>]*>(.*?)</title\\s*>", options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: head, range: NSRange(head.startIndex..., in: head)),
              let range = Range(match.range(at: 1), in: head) else { return nil }
        return CardTitle.normalize(decodeEntities(replacing("<[^>]*>", in: String(head[range]))))
    }
    private static func decodeEntities(_ text: String) -> String {
        let names = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
            "ndash": "–", "mdash": "—", "hellip": "…", "copy": "©", "reg": "®", "trade": "™", "middot": "·",
            "laquo": "«", "raquo": "»", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”",
            "bull": "•", "eacute": "é", "ouml": "ö", "uuml": "ü", "auml": "ä", "times": "×", "euro": "€"]
        guard let regex = try? NSRegularExpression(pattern: "&(#x[0-9a-f]+|#[0-9]+|[a-z]+);", options: .caseInsensitive) else { return text }
        var result = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: result), let content = Range(match.range(at: 1), in: text) else { continue }
            let entity = String(text[content]).lowercased()
            let number: UInt32? = entity.hasPrefix("#x") ? UInt32(entity.dropFirst(2), radix: 16)
                : (entity.hasPrefix("#") ? UInt32(entity.dropFirst()) : nil)
            if let replacement = number.flatMap(UnicodeScalar.init).map(String.init) ?? names[entity] {
                result.replaceSubrange(range, with: replacement)
            }
        }
        return result
    }
}
public enum CardTitle {
    public static func normalize(_ value: String?) -> String? {
        guard let value else { return nil }
        let title = value.components(separatedBy: CharacterSet.whitespacesAndNewlines.union(.controlCharacters))
            .filter { !$0.isEmpty }.joined(separator: " ")
        return title.isEmpty ? nil : String(title.prefix(200)).trimmingCharacters(in: .whitespaces)
    }
}
