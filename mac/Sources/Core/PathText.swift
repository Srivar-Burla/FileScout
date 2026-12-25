import Foundation

// Reading a path out of pasted or typed text. No AppKit here, so it can be checked
// on its own and mirrored by a Windows port.

/// True for text that reads as a path: /..., ~/..., or a file:// URL.
func looksLikePath(_ s: String) -> Bool {
    let t = unwrapped(cleaned(s))
    return t.hasPrefix("/") || t == "~" || t.hasPrefix("~/") || t.hasPrefix("file://")
}

/// Turns pasted or typed text into an absolute path, with ~ as the home folder. The
/// text as it stands wins when it exists; otherwise the ways a path gets dressed up
/// on its way through the clipboard are undone one by one (quotes or backticks around
/// it, Terminal's backslashes, %20, a full stop after it) until one of them exists.
/// When none does, the plain reading comes back, for the caller to report as missing;
/// text that isn't a path at all gives an empty string.
///
/// `prefilled` is what the path box held before the person edited it. Pasting without
/// clearing it leaves "/Users/me/Documents~/Downloads"; the pasted part is what counts.
func normalizePath(_ s: String, prefilled: String = "",
                   exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> String {
    let line = cleaned(s)
    guard !line.isEmpty else { return "" }
    let bare = unwrapped(line)

    var readings = [line, bare]
    if prefilled.count > 1 {
        if bare.hasPrefix(prefilled) {
            let rest = unwrapped(cleaned(String(bare.dropFirst(prefilled.count))))
            if looksLikePath(rest) { readings.append(rest) }
        }
        if bare.hasSuffix(prefilled) {
            let rest = unwrapped(cleaned(String(bare.dropLast(prefilled.count))))
            if looksLikePath(rest) { readings.append(rest) }
        }
    }
    // "/Users/me/~/Downloads": a ~ step starts again from the home folder.
    if let r = bare.range(of: "/~/", options: .backwards) { readings.append("~/" + bare[r.upperBound...]) }

    for reading in readings {
        let shell = unescaped(reading)
        var forms = [reading, shell]
        if let decoded = reading.removingPercentEncoding { forms.append(decoded) }
        for form in forms {
            let p = absolute(form)
            if p.hasPrefix("/"), exists(p) { return p }
        }
        let trimmed = unwrapped(shell.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:")))
        if trimmed != shell, trimmed.hasPrefix("/") || trimmed.hasPrefix("~") {
            let p = absolute(trimmed)
            if exists(p) { return p }
        }
    }
    let plain = absolute(unescaped(bare))
    return plain.hasPrefix("/") ? plain : ""
}

/// The first line with something on it, without the characters that can't be seen
/// (zero-width marks, no-break spaces) and with a look-alike ~ made a real one.
private func cleaned(_ s: String) -> String {
    let invisible: Set<UInt32> = [0x200B, 0x200E, 0x200F, 0x2060, 0xFEFF]
    var seen = String.UnicodeScalarView()
    for u in s.unicodeScalars where !invisible.contains(u.value) { seen.append(u.value == 0xA0 ? " " : u) }
    var t = String(seen).components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .first { !$0.isEmpty } ?? ""
    if let first = t.first, "\u{02DC}\u{223C}\u{FF5E}".contains(first) {
        let rest = t.dropFirst()
        if rest.isEmpty || rest.hasPrefix("/") { t = "~" + rest }
    }
    return t
}

/// Without the quotes, backticks or angle brackets around it.
private func unwrapped(_ s: String) -> String {
    let t = s.trimmingCharacters(in: CharacterSet(charactersIn: "\"'`<>\u{2018}\u{2019}\u{201C}\u{201D}"))
    return t == s ? s : cleaned(t)
}

/// Terminal's way of writing special characters: "\ " is a space, "\(" a bracket.
private func unescaped(_ s: String) -> String {
    var out = "", escaping = false
    for c in s {
        if c == "\\" && !escaping { escaping = true; continue }
        out.append(c); escaping = false
    }
    if escaping { out.append("\\") }
    return out
}

private func absolute(_ s: String) -> String {
    var t = s
    if t.hasPrefix("file://") {
        let rest = String(t.dropFirst("file://".count))
        if rest.hasPrefix("~") { t = rest } else if let u = URL(string: t) { t = u.path }
    }
    t = (t as NSString).expandingTildeInPath
    return (t as NSString).standardizingPath
}
