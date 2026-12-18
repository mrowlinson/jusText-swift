import Foundation

// SHOULD-2: compiled once at load (was per-call; P4 raised call volume
// to one per blank node). ICU escapes \x{FEFF}/\x{FFFE} rather than
// literal noncharacter code points in the pattern.
private let multipleWhitespacePattern = try! NSRegularExpression(pattern: "[\\s\\x{FEFF}\\x{FFFE}]+")

/// Replace runs of whitespace with "\n" if the run contains a newline/carriage-return, else " ".
func normalizeWhitespace(_ string: String) -> String {
    guard !string.isEmpty else { return string }

    // Collect all matches in one pass, then apply in reverse so indices stay valid.
    // BOM chars U+FEFF/U+FFFE are not matched by \s but carry no content (upstream 9fa2b06, P8).
    // Verified against the clone: 9fa2b06 changed MULTIPLE_WHITESPACE_PATTERN
    // (normalize_whitespace, mid-text included) and added upstream test
    // test_normalize_byte_order_marks: "hello\u{FEFF}world\u{FFFE}!" -> "hello world !".
    // So the mid-text regex change is upstream-faithful, not a Swift invention.
    let nsString = string as NSString
    let range = NSRange(location: 0, length: nsString.length)
    let matches = multipleWhitespacePattern.matches(in: string, range: range)

    var result = string
    for match in matches.reversed() {
        let matchedText = nsString.substring(with: match.range)
        let replacement = matchedText.contains("\n") || matchedText.contains("\r") ? "\n" : " "
        let swiftRange = Range(match.range, in: result)!
        result.replaceSubrange(swiftRange, with: replacement)
    }
    return result
}

func isBlank(_ string: String) -> Bool {
    // P8 (9fa2b06): U+FEFF/U+FFFE count as whitespace for blankness too.
    string.isEmpty || string.allSatisfy { ch in
        ch.isWhitespace || ch.unicodeScalars.contains { $0.value == 0xFEFF || $0.value == 0xFFFE }
    }
}

/// Return the set of available built-in stoplist language names.
public func getStoplists() -> Set<String> {
    guard let url = Bundle.module.url(forResource: "Stoplists", withExtension: nil) else {
        return []
    }
    guard let contents = try? FileManager.default.contentsOfDirectory(
        at: url, includingPropertiesForKeys: nil) else {
        return []
    }
    return Set(contents.compactMap { url -> String? in
        guard url.pathExtension == "txt" else { return nil }
        return url.deletingPathExtension().lastPathComponent
    })
}

/// Load a built-in stoplist by language name (e.g. "English").
public func getStoplist(_ language: String) throws -> Set<String> {
    guard let url = Bundle.module.url(
        forResource: language, withExtension: "txt", subdirectory: "Stoplists") else {
        throw JusTextError.missingStoplist(language)
    }
    let text = try String(contentsOf: url, encoding: .utf8)
    return Set(text.components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        .filter { !$0.isEmpty })
}
