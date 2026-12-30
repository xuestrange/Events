import SwiftUI

/// Identify links locally, preserving the event's original, selectable text.
enum EventLinks {
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    static func attributed(_ text: String) -> AttributedString {
        var result = AttributedString(text)
        guard let detector else { return result }

        let matches = detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
        for match in matches {
            guard var url = match.url, var range = Range(match.range, in: text) else { continue }
            // A URL can contain balanced parentheses. A surrounding pair in
            // the prose can otherwise leave an extra ')' in the destination.
            let visible = text[range]
            if visible.last == ")", visible.count(where: { $0 == ")" }) > visible.count(where: { $0 == "(" }),
               url.absoluteString.hasSuffix(")"),
               let shorter = URL(string: String(url.absoluteString.dropLast())) {
                range = range.lowerBound..<text.index(before: range.upperBound)
                url = shorter
            }
            guard let span = Range(range, in: result) else { continue }
            highlight(url, in: &result[span])
        }
        return result
    }

    static func attributed(url: URL) -> AttributedString {
        // The structured URL field already has an exact destination. Do not
        // strip query characters, fragments or punctuation from it.
        var result = AttributedString(url.absoluteString)
        let span = result.startIndex..<result.endIndex
        highlight(url, in: &result[span])
        return result
    }

    private static func highlight(_ url: URL, in text: inout AttributedSubstring) {
        switch url.scheme?.lowercased() {
        case "http", "https":
            guard let host = url.host, !host.isEmpty else { return }
        case "mailto", "facetime", "facetime-audio", "zoommtg", "msteams", "webex":
            break
        default:
            return
        }
        text.link = url
        text.foregroundColor = Color(nsColor: .linkColor)
        text.underlineStyle = .single
    }
}
