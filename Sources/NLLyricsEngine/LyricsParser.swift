import Foundation

enum LyricsParser {
    static func parse(_ raw: String, source: LyricDocument.SourceKind = .platform) -> LyricDocument {
        let linesRaw = raw.components(separatedBy: .newlines)
        let timeRx = try? NSRegularExpression(pattern: "\\[(\\d{1,2}):(\\d{2})(?:\\.(\\d{1,3}))?\\]")
        let roleRx = try? NSRegularExpression(pattern: "^\\s*([男女合])\\s*[:：]\\s*")

        var parsed: [LyricLine] = []
        var hasWordTiming = false

        for (lineIdx, rawLine) in linesRaw.enumerated() {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, let timeRx else { continue }
            let ns = trimmed as NSString
            let matches = timeRx.matches(in: trimmed, range: NSRange(location: 0, length: ns.length))
            guard let firstMatch = matches.first else { continue }

            let minVal = Int(ns.substring(with: firstMatch.range(at: 1))) ?? 0
            let secVal = Int(ns.substring(with: firstMatch.range(at: 2))) ?? 0
            let msStr = firstMatch.range(at: 3).location != NSNotFound ? ns.substring(with: firstMatch.range(at: 3)) : "0"
            let msVal = msStr.count == 2 ? (Int(msStr) ?? 0) * 10 : (Int(msStr) ?? 0)
            let startMs = (minVal * 60 + secVal) * 1000 + msVal

            let contentStart = matches.last!.range.upperBound
            var body = ns.substring(from: contentStart).trimmingCharacters(in: .whitespaces)
            if body.isEmpty { continue }

            var role: VoiceRole? = nil
            if let roleRx, let rm = roleRx.firstMatch(in: body, range: NSRange(location: 0, length: (body as NSString).length)) {
                let tag = (body as NSString).substring(with: rm.range(at: 1))
                role = VoiceRole(rawValue: tag)
                body = (body as NSString).substring(from: rm.range.upperBound)
            }

            // Support optional inline <durationMs> word tags or split into rhythmic tokens
            let words: [LyricWord]
            if body.contains("<") {
                hasWordTiming = true
                words = parseInlineWordTags(body, lineStartMs: startMs, lineIdx: lineIdx)
            } else {
                let chunks = tokenizePhrase(body)
                let estTotal = 3600
                let perWord = max(240, estTotal / max(1, chunks.count))
                words = chunks.enumerated().map { wi, txt in
                    LyricWord(id: "\(lineIdx)_\(wi)", text: txt, startMs: startMs + wi * perWord, durationMs: wi == chunks.count - 1 ? 820 : perWord)
                }
            }

            parsed.append(
                LyricLine(
                    id: "\(lineIdx)_\(startMs)",
                    startMs: startMs,
                    endMs: startMs + 4200,
                    role: role,
                    words: words,
                    translation: nil,
                    romanization: nil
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

    private static func parseInlineWordTags(_ body: String, lineStartMs: Int, lineIdx: Int) -> [LyricWord] {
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

            let lrcRaw: String? = (json["lrc"] as? [String: Any])?["lyric"] as? String
                ?? (json["data"] as? [String: Any]).flatMap { ($0["lrc"] as? [String: Any])?["lyric"] as? String }
                ?? json["lyric"] as? String
            if let lrcRaw, !lrcRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let doc = parse(lrcRaw, source: .platform)
                if !doc.lines.isEmpty {
                    return doc
                }
            }
        }
        return nil
    }
}
