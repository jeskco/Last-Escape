import Foundation

/// Turns ESPN's story HTML into plain reading blocks (no WebView needed).
enum HTMLText {
    static func blocks(from html: String) -> [ArticleBlock] {
        var s = html
        // Drop embedded widgets, related-story boxes, figures and scripts.
        for tag in ["aside", "figure", "script", "style", "iframe", "table"] {
            s = s.replacingOccurrences(of: "<\(tag)[^>]*>.*?</\(tag)>", with: " ", options: [.regularExpression, .caseInsensitive])
        }
        s = s.replacingOccurrences(of: "\\s*\\n\\s*", with: " ", options: .regularExpression)

        guard let regex = try? NSRegularExpression(pattern: "<(p|h[1-4]|li|blockquote)[^>]*>(.*?)</\\1>", options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        let ns = s as NSString
        var out: [ArticleBlock] = []
        for m in regex.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            let tag = ns.substring(with: m.range(at: 1)).lowercased()
            let inner = ns.substring(with: m.range(at: 2))
            let text = decode(strip(inner)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.count > 1 else { continue }
            let i = out.count
            switch tag {
            case "p": out.append(.text(i, text))
            case "li": out.append(.text(i, "•  " + text))
            case "blockquote": out.append(.quote(i, text))
            default: out.append(.heading(i, text))
            }
        }
        return out
    }

    static func strip(_ s: String) -> String {
        s.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    }

    static func decode(_ input: String) -> String {
        var s = input
        let named: [String: String] = ["&amp;": "&", "&quot;": "\"", "&apos;": "'", "&#39;": "'", "&lt;": "<", "&gt;": ">",
                                       "&nbsp;": " ", "&mdash;": "—", "&ndash;": "–", "&rsquo;": "’", "&lsquo;": "‘",
                                       "&ldquo;": "“", "&rdquo;": "”", "&hellip;": "…"]
        for (k, v) in named { s = s.replacingOccurrences(of: k, with: v) }
        // Numeric entities: &#8217; / &#x2019;
        if let re = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);") {
            let ns = s as NSString
            var result = ""
            var last = 0
            for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                result += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                let isHex = ns.substring(with: m.range(at: 1)) == "x"
                let digits = ns.substring(with: m.range(at: 2))
                if let code = UInt32(digits, radix: isHex ? 16 : 10), let scalar = Unicode.Scalar(code) {
                    result += String(Character(scalar))
                }
                last = m.range.location + m.range.length
            }
            result += ns.substring(from: last)
            s = result
        }
        return s
    }
}
