import Foundation

// RTF math destinations carry editable equation structure, not an image.
// Unsupported syntax remains visible as linear text.
@MainActor
enum NativeWordMath {
    static func escape(_ s: String) -> String {
        s.utf16.map { u -> String in
            switch u {
            case 92, 123, 125: return "\\" + String(UnicodeScalar(u)!)
            case 32...126: return String(UnicodeScalar(u)!)
            default: return "\\u\(Int16(bitPattern: u))?"
            }
        }.joined()
    }

    private static func run(_ s: String) -> String { "{\\mr " + escape(s) + "}" }
    private static func group(_ s: String, _ body: String) -> String { "{\\" + s + " " + body + "}" }

    private static func outer(_ s: String) -> String? {
        guard s.first == "(", s.last == ")" else { return nil }
        var depth = 0
        for (i,c) in s.enumerated() {
            if c == "(" { depth += 1 }
            if c == ")" { depth -= 1 }
            if depth == 0 && i < s.count - 1 { return nil }
        }
        return depth == 0 ? String(s.dropFirst().dropLast()) : nil
    }
    private static func top(_ s: String, chars: String) -> String.Index? {
        var depth = 0
        for i in s.indices {
            let c = s[i]
            if c == "(" { depth += 1 }
            else if c == ")" { depth -= 1 }
            else if depth == 0 && chars.contains(c) && i != s.startIndex { return i }
        }
        return nil
    }
    private static func operand(_ s: String, depth: Int) -> String {
        render(outer(s) ?? s, depth: depth+1)
    }
    static func render(_ input: String, depth: Int = 0) -> String {
        let s = input.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, depth < 40 else { return run(s) }
        if let i = top(s, chars: "=≈≤≥<>") {
            return render(String(s[..<i]), depth: depth+1) + run(String(s[i])) + render(String(s[s.index(after: i)...]), depth: depth+1)
        }
        if let i = top(s, chars: "+−-") {
            return render(String(s[..<i]), depth: depth+1) + run(String(s[i])) + render(String(s[s.index(after: i)...]), depth: depth+1)
        }
        if s.hasPrefix("∑_"), let split = top(s, chars: " ") {
            let head = String(s[..<split])
            let tail = String(s[s.index(after: split)...])
            if let caret = top(head, chars: "^") {
                let lower = String(head[head.index(head.startIndex, offsetBy: 2)..<caret])
                let upper = String(head[head.index(after: caret)...])
                return group("mnary", group("mnaryPr", group("mchr", escape("∑"))) + group("msub", operand(lower, depth: depth)) + group("msup", operand(upper, depth: depth)) + group("me", operand(tail, depth: depth)))
            }
        }
        if let i = top(s, chars: "·×") {
            return render(String(s[..<i]), depth: depth+1) + run(String(s[i])) + render(String(s[s.index(after: i)...]), depth: depth+1)
        }
        if let i = top(s, chars: "/") {
            return group("mf", group("mfPr", group("mtype", "bar")) + group("mnum", operand(String(s[..<i]), depth: depth)) + group("mden", operand(String(s[s.index(after: i)...]), depth: depth)))
        }
        if let i = top(s, chars: "_^") {
            let base = String(s[..<i])
            let suffix = String(s[s.index(after: i)...])
            if s[i] == "_", let j = top(suffix, chars: "^") {
                return group("msSubSup", group("me", render(base, depth: depth+1)) + group("msub", operand(String(suffix[..<j]), depth: depth)) + group("msup", operand(String(suffix[suffix.index(after: j)...]), depth: depth)))
            }
            return group(s[i] == "_" ? "msSub" : "msSup", group("me", render(base, depth: depth+1)) + group(s[i] == "_" ? "msub" : "msup", operand(suffix, depth: depth)))
        }
        if s.hasPrefix("√"), let inside = outer(String(s.dropFirst())) {
            return group("mrad", group("mradPr", group("mdegHide", "1")) + group("mdeg", "") + group("me", render(inside, depth: depth+1)))
        }
        if let inside = outer(s) {
            return run("(") + render(inside, depth: depth+1) + run(")")
        }
        return run(s)
    }
    static func rtf(_ raw: String) -> Data? {
        var hasMath = false
        var inFence = false
        var lines: [String] = []
        for line in raw.components(separatedBy: "\n") {
            let s = line.trimmingCharacters(in: .whitespaces)
            if s.hasPrefix("~~~") || s.hasPrefix(String(repeating: String(UnicodeScalar(96)!), count: 3)) {
                inFence.toggle()
                lines.append(escape(line))
                continue
            }
            let tick = Character(UnicodeScalar(96)!)
            if !inFence, s.first == tick, s.last == tick, s.count > 2 {
                let expr = String(s.dropFirst().dropLast())
                if expr.contains("=") || expr.contains("/") || expr.contains("∑") || expr.contains("√") || expr.contains("^") {
                    hasMath = true
                    lines.append("{\\mmath {\\*\\moMath " + render(expr) + "}}")
                    continue
                }
            }
            lines.append(escape(AnswerFormatting.plain(line)))
        }
        guard hasMath else { return nil }
        return Data(("{\\rtf1\\ansi\\uc1\\deff0{\\fonttbl{\\f0 Arial;}{\\f1 Cambria Math;}}\\f0\\fs24 " + lines.joined(separator: "\\par\n") + "}").utf8)
    }

    static func smokeTest() throws {
        let tick = String(UnicodeScalar(96)!)
        let sample = "Nutidsværdi:\n" + tick + "PV=FV/((1+r)^n)" + tick
        guard let data = rtf(sample), let output = String(data: data, encoding: .utf8),
              output.contains("\\moMath"), output.contains("\\mf "), output.contains("\\mnum"),
              output.contains("\\mden"), output.contains("\\msSup"), output.contains("\\u230?") else {
            throw SmartiiError.message("Structured RTF fraction test failed")
        }
        let sum = render("∑_(t=1)^(n) (CF_t/((1+r)^t))")
        guard sum.contains("\\mnary"), sum.contains("\\msub"), sum.contains("\\msup"), sum.contains("\\mf"),
              rtf("Ordinary text") == nil else {
            throw SmartiiError.message("Structured RTF summation test failed")
        }
        print("PASS: structured RTF math fractions, powers, summations and plain text fallback")
    }
}
