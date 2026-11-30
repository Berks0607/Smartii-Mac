import Cocoa

@MainActor
enum AnswerFormatting {
    private static func inline(_ line: String) -> NSAttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        if let parsed = try? AttributedString(markdown: line, options: options) {
            let result = NSMutableAttributedString(string: "")
            for run in parsed.runs {
                let piece = String(parsed.characters[run.range])
                var font = NSFont.systemFont(ofSize: 13)
                var attributes: [NSAttributedString.Key: Any] = [:]
                if let intent = run.inlinePresentationIntent {
                    if intent.contains(.code) { font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular) }
                    if intent.contains(.stronglyEmphasized) { font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) }
                    if intent.contains(.emphasized) { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
                    if intent.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
                }
                attributes[.font] = font
                if let link = run.link { attributes[.link] = link }
                result.append(NSAttributedString(string: piece, attributes: attributes))
            }
            return result
        }
        return NSAttributedString(string: line)
    }

    static func rich(_ raw: String) -> NSAttributedString {
        let result = NSMutableAttributedString(string: "")
        var fence: String?
        var emitted = false
        let tick = String(UnicodeScalar(96)!)
        for line in raw.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let active = fence {
                if trimmed.hasPrefix(active) && trimmed.dropFirst(active.count).allSatisfy({ $0 == active.first || $0.isWhitespace }) {
                    fence = nil
                    continue
                }
            } else if trimmed.hasPrefix(String(repeating: tick, count: 3)) || trimmed.hasPrefix("~~~") {
                let marker = trimmed.first!
                fence = String(trimmed.prefix(while: { $0 == marker }))
                continue
            }
            if emitted { result.append(NSAttributedString(string: "\n")) }
            emitted = true
            if fence != nil {
                result.append(NSAttributedString(string: line, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)]))
                continue
            }
            var prose = line
            if let range = prose.range(of: #"^\s{0,3}#{1,6}\s+"#, options: .regularExpression) {
                prose.removeSubrange(range)
            }
            if let range = prose.range(of: #"^\s{0,3}>\s?"#, options: .regularExpression) {
                prose.removeSubrange(range)
            }
            result.append(inline(prose))
        }
        return result
    }

    // Remove an explicit question/answer preamble or an exact repeated typed
    // question. Never guess which substantive answer paragraphs to discard.
    static func answerOnly(_ raw: String, question: String) -> String {
        var result = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty, result.hasPrefix(q), result.count > q.count {
            let suffix = result.dropFirst(q.count)
            if suffix.first?.isNewline == true {
                result = String(suffix).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        let questionLabel = #"(?i)^\s*(?:\*\*)?(?:question|spørgsmål)(?:\*\*)?\s*:(?:\*\*)?"#
        let answerLabel = #"(?im)^\s*(?:\*\*)?(?:answer|svar)(?:\*\*)?\s*:(?:\*\*)?\s*"#
        if result.range(of: questionLabel, options: .regularExpression) != nil,
           let label = result.range(of: answerLabel, options: .regularExpression) {
            let candidate = String(result[label.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !candidate.isEmpty { result = candidate }
        } else if let label = result.range(of: answerLabel, options: .regularExpression), label.lowerBound == result.startIndex {
            let candidate = String(result[label.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !candidate.isEmpty { result = candidate }
        }
        return result.isEmpty ? raw : result
    }

    static func plain(_ raw: String) -> String { rich(raw).string }

    static func copy(_ raw: String, format: Settings.ClipboardFormat, nativeMath: Bool = true) {
        let pb = NSPasteboard.general
        pb.clearContents()
        if format == .markdown {
            pb.setString(raw, forType: .string)
            return
        }
        let rendered = rich(raw)
        pb.setString(rendered.string, forType: .string)
        if nativeMath && Settings.shared.wordMathFormat, let data = NativeWordMath.rtf(raw) {
            pb.setData(data, forType: .rtf)
            return
        }
        if format == .rich, let data = try? rendered.data(from: NSRange(location: 0, length: rendered.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]) {
            pb.setData(data, forType: .rtf)
        }
    }

    static func smokeTest() throws {
        try NativeWordMath.smokeTest()
        let tick = String(UnicodeScalar(96)!)
        let formula = "r_(FR)=(1+0,017)/(1+0,008)-1≈0,8929%"
        guard plain(tick + formula + tick) == formula else {
            throw SmartiiError.message("UnicodeMath equation changed during clipboard formatting")
        }
        let power = "PV=FV/(1+r)^n"
        guard plain(tick + power + tick) == power else {
            throw SmartiiError.message("Word equation power changed during formatting")
        }
        guard answerOnly("**Question:** What is 2+2?\n**Answer:** 4", question: "Screenshot") == "4",
              answerOnly("What is 2+2?\n4", question: "What is 2+2?") == "4",
              answerOnly("1. Four\n2. Five", question: "Screenshot") == "1. Four\n2. Five" else {
            throw SmartiiError.message("Answer-only formatting failed")
        }
        let fence = String(repeating: String(UnicodeScalar(96)!), count: 3)
        let sample = "# Heading\n**Bold** and *italic*\n- Item\n" + fence + "swift\nlet x = 2 ** 3\n" + fence
        let expected = "Heading\nBold and italic\n- Item\nlet x = 2 ** 3"
        guard plain(sample) == expected else {
            throw SmartiiError.message("Plain formatting mismatch: " + plain(sample))
        }
        copy(sample, format: .markdown)
        guard NSPasteboard.general.string(forType: .string) == sample else {
            throw SmartiiError.message("Raw Markdown clipboard mismatch")
        }
        copy(sample, format: .rich)
        guard NSPasteboard.general.string(forType: .string) == expected,
              NSPasteboard.general.data(forType: .rtf) != nil else {
            throw SmartiiError.message("Rich clipboard mismatch")
        }
        copy(sample, format: .plain)
        guard NSPasteboard.general.string(forType: .string) == expected else {
            throw SmartiiError.message("Plain clipboard mismatch")
        }
    }
}
