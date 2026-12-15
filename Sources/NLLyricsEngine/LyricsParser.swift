import Foundation

enum LyricsParser {
    static func parse(_ raw: String, source: LyricDocument.SourceKind = .platform) -> LyricDocument {
        parse(raw, translationRaw: nil, romanizationRaw: nil, source: source)
    }

    static func parse(
        _ raw: String,
        translationRaw: String?,
        romanizationRaw: String?,
        source: LyricDocument.SourceKind = .platform
    ) -> LyricDocument {
        let transEntries = parseTimedEntries(translationRaw)
        let romaEntries = parseTimedEntries(romanizationRaw)
        let mainEntries = parseTimedEntries(raw)

        let roleRx = try? NSRegularExpression(pattern: "^\\s*([男女合])\\s*[:：]\\s*")
        var parsed: [LyricLine] = []
        var hasWordTiming = false

        for (lineIdx, entry) in mainEntries.enumerated() {
            var body = entry.body
            var role: VoiceRole? = nil
            if let roleRx, let rm = roleRx.firstMatch(in: body, range: NSRange(location: 0, length: (body as NSString).length)) {
                let tag = (body as NSString).substring(with: rm.range(at: 1))
                role = VoiceRole(rawValue: tag)
                body = (body as NSString).substring(from: rm.range.upperBound)
            }

            let words: [LyricWord]
            if body.contains("<") && body.contains(">") {
                hasWordTiming = true
                words = parseInlineWordTags(body, lineStartMs: entry.startMs, lineIdx: lineIdx)
            } else if body.contains("(") && body.contains(")") && body.contains(",") {
                let yrcWords = parseYRCParenWordTags(body, lineIdx: lineIdx)
                if !yrcWords.isEmpty {
                    hasWordTiming = true
                    words = yrcWords
                } else {
                    words = buildEstimatedWords(body, lineStartMs: entry.startMs, lineIdx: lineIdx)
                }
            } else {
                words = buildEstimatedWords(body, lineStartMs: entry.startMs, lineIdx: lineIdx)
            }

            parsed.append(
                LyricLine(
                    id: "\(lineIdx)_\(entry.startMs)",
                    startMs: entry.startMs,
                    endMs: entry.startMs + 4200,
                    role: role,
                    words: words,
                    translation: closestMatch(for: entry.startMs, in: transEntries),
                    romanization: closestMatch(for: entry.startMs, in: romaEntries)
                )
            )
        }

        parsed.sort { $0.startMs < $1.startMs }
        for i in parsed.indices {
            if i + 1 < parsed.count {
                parsed[i].endMs = max(parsed[i].startMs + 600, parsed[i + 1].startMs)
            }
        }
        return LyricDocument(source: source, lines: parsed, hasWordTiming: hasWordTiming)
    }

    private static func parseTimedEntries(_ raw: String?) -> [(startMs: Int, body: String)] {
        guard let raw, !raw.isEmpty,
              let timeRx = try? NSRegularExpression(pattern: "\\[(\\d{1,2}):(\\d{2})(?:\\.(\\d{1,3}))?\\]") else {
            return []
        }
        var out: [(Int, String)] = []
        for rawLine in raw.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let ns = trimmed as NSString
            let matches = timeRx.matches(in: trimmed, range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty else { continue }
            let contentStart = matches.last!.range.upperBound
            let body = ns.substring(from: contentStart).trimmingCharacters(in: .whitespaces)
            guard !body.isEmpty else { continue }

            for m in matches {
                let minVal = Int(ns.substring(with: m.range(at: 1))) ?? 0
                let secVal = Int(ns.substring(with: m.range(at: 2))) ?? 0
                let msStr = m.range(at: 3).location != NSNotFound ? ns.substring(with: m.range(at: 3)) : "0"
                let msVal = msStr.count == 2 ? (Int(msStr) ?? 0) * 10 : (msStr.count == 1 ? (Int(msStr) ?? 0) * 100 : (Int(msStr) ?? 0))
                let startMs = (minVal * 60 + secVal) * 1000 + msVal
                out.append((startMs, body))
            }
        }
        return out.sorted { $0.0 < $1.0 }
    }

    private static func closestMatch(for ms: Int, in entries: [(startMs: Int, body: String)]) -> String? {
        var best: (delta: Int, text: String)? = nil
        for e in entries {
            let d = abs(e.startMs - ms)
            if d <= 350, (best == nil || d < best!.delta) {
                best = (d, e.body)
            }
        }
        return best?.text
    }

    private static func buildEstimatedWords(_ body: String, lineStartMs: Int, lineIdx: Int) -> [LyricWord] {
        let chunks = tokenizePhrase(body)
        let estTotal = 3600
        let perWord = max(240, estTotal / max(1, chunks.count))
        return chunks.enumerated().map { wi, txt in
            LyricWord(id: "\(lineIdx)_\(wi)", text: txt, startMs: lineStartMs + wi * perWord, durationMs: wi == chunks.count - 1 ? 820 : perWord)
        }
    }

    private static func parseYRCParenWordTags(_ body: String, lineIdx: Int) -> [LyricWord] {
        // Matches YRC/QRC token pattern: (startMs,durationMs)text
        guard let rx = try? NSRegularExpression(pattern: "\\((\\d+),(\\d+)(?:,\\d+)?\\)([^\\(]+)") else { return [] }
        let ns = body as NSString
        let matches = rx.matches(in: body, range: NSRange(location: 0, length: ns.length))
        return matches.enumerated().compactMap { idx, m in
            guard m.numberOfRanges >= 4 else { return nil }
            let start = Int(ns.substring(with: m.range(at: 1))) ?? 0
            let dur = max(120, Int(ns.substring(with: m.range(at: 2))) ?? 350)
            let txt = ns.substring(with: m.range(at: 3))
            guard !txt.isEmpty else { return nil }
            return LyricWord(id: "\(lineIdx)_\(idx)", text: txt, startMs: start, durationMs: dur)
        }
    }

    private static func parseInlineWordTags(_ body: String, lineStartMs: Int, lineIdx: Int) -> [LyricWord] {
        if let rx = try? NSRegularExpression(pattern: "<(\\d+),(\\d+)(?:,\\d+)?>([^<]+)") {
            let ns = body as NSString
            let matches = rx.matches(in: body, range: NSRange(location: 0, length: ns.length))
            if !matches.isEmpty {
                return matches.enumerated().compactMap { idx, m in
                    let offset = Int(ns.substring(with: m.range(at: 1))) ?? (idx * 350)
                    let dur = max(120, Int(ns.substring(with: m.range(at: 2))) ?? 350)
                    let txt = ns.substring(with: m.range(at: 3))
                    return LyricWord(id: "\(lineIdx)_\(idx)", text: txt, startMs: lineStartMs + offset, durationMs: dur)
                }
            }
        }
        let stripped = body.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        let parts = tokenizePhrase(stripped)
        return parts.enumerated().map { idx, txt in
            LyricWord(id: "\(lineIdx)_\(idx)", text: txt, startMs: lineStartMs + idx * 380, durationMs: 380)
        }
    }

    private static func tokenizePhrase(_ text: String) -> [String] {
        let spaceParts = text.split(separator: " ").map(String.init)
        if spaceParts.count >= 2 { return spaceParts.map { $0 + " " } }
        var tokens: [String] = []
        var buf = ""
        for ch in text {
            buf.append(ch)
            if buf.count >= 3 || ch == " " {
                tokens.append(buf)
                buf = ""
            }
        }
        if !buf.isEmpty { tokens.append(buf) }
        return tokens.isEmpty ? [text] : tokens
    }

    static func fetchFromLRCLIB(title: String, artist: String) async -> LyricDocument? {
        var comps = URLComponents(string: "https://lrclib.net/api/get")
        comps?.queryItems = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist)
        ]
        guard let url = comps?.url else { return nil }
        guard let (data, resp) = try? await URLSession.shared.data(from: url),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let synced = json["syncedLyrics"] as? String, !synced.isEmpty else { return nil }
        return parse(synced, source: .lrclib)
    }

    /// Queries cloud lyric mirrors declared in a user-imported lx-userapi-v2 JSON bundle.
    static func fetchFromCloudMirrors(songID: String, mirrors: [String]) async -> LyricDocument? {
        let cleanID = songID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanID.isEmpty, cleanID.allSatisfy(\.isNumber) else { return nil }

        for base in mirrors {
            let normalized = base.hasSuffix("/") ? base : base + "/"
            let target = "\(normalized)ncm/lyric?id=\(cleanID)"
            guard let url = try? SSRFGuard.validateExternalScriptURL(target, strictHTTPS: true) else { continue }
            var req = URLRequest(url: url, timeoutInterval: 6)
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }

            let dataObj = json["data"] as? [String: Any]
            let lrcRaw = (json["lrc"] as? [String: Any])?["lyric"] as? String
                ?? (dataObj?["lrc"] as? [String: Any])?["lyric"] as? String
                ?? json["lyric"] as? String
            let tlyricRaw = (json["tlyric"] as? [String: Any])?["lyric"] as? String
                ?? (dataObj?["tlyric"] as? [String: Any])?["lyric"] as? String
            let romaRaw = (json["romalrc"] as? [String: Any])?["lyric"] as? String
                ?? (dataObj?["romalrc"] as? [String: Any])?["lyric"] as? String
            if let lrcRaw, !lrcRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let doc = parse(lrcRaw, translationRaw: tlyricRaw, romanizationRaw: romaRaw, source: .platform)
                if !doc.lines.isEmpty {
                    return doc
                }
            }
        }
        return nil
    }
}
