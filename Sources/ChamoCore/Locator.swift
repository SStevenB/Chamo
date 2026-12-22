import Foundation
import CoreGraphics

/// One piece of recognized text, in pixel coordinates with a top-left origin.
public struct OCRLine: Equatable {
    public var text: String
    public var rect: CGRect
    public init(text: String, rect: CGRect) {
        self.text = text
        self.rect = rect
    }
}

/// Finds WHERE the question is, not what it says. The result is a crop rectangle, so diagrams, code and
/// odd option labels come along untouched. It errs on the generous side: a bit of extra page is harmless,
/// a missing option is not. Returns nil when nothing looks like a question (the caller sends the whole window).
public enum Locator {

    struct Row {
        var text: String
        var rect: CGRect
    }

    enum Kind { case letter, number }

    struct Label: Equatable {
        var kind: Kind
        var index: Int      // 1 = "A" or "1"
        var strong: Bool    // has punctuation: "a:", "1)", "(B)"
        var text: String
    }

    // MARK: Patterns

    private static func re(_ p: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p, options: [.caseInsensitive])
    }
    private static func has(_ r: NSRegularExpression, _ s: String) -> Bool {
        r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    /// Radio/checkbox glyphs, or a radio circle that OCR read as a letter: "O A. Oxygen".
    private static let radioRE = re("^([○◯●◉⦿⚪⚫□☐■•·°]\\s*|[O0Q@©®]\\s+(?=[\\(\\[]?[A-H1-9]\\s?[\\.\\)\\]:]))")
    /// "a: hi", "A. hi", "(a) hi", "1) hi", "2: hi"
    private static let strongRE = re("^[\\(\\[]?([A-H]|[1-9])\\s?[\\.\\)\\]:]\\s*(\\S.*)?$")
    /// "a 3", "1 hi"
    private static let weakRE = re("^([A-H]|[1-9])\\s+(\\S.*)$")
    private static let headerRE = re("^(question\\s*\\d+\\b|#\\s?\\d+\\b|q\\s*\\d+\\s*[\\.:\\)])")   // a bare "Q1" may be a table cell
    private static let numberedStemRE = re("^\\d{1,3}\\s?[\\.\\)]\\s*[A-Z]")

    private static let askRE = re("\\?|__|select (all|one|two|three|the)\\b|choose (all|one|two|three|the)\\b|true or false|^(which|what|who|how|why)\\b")

    // These allow for misread characters: "0 / 1 point" often comes out as "O I I point".
    private static let types = "(multiple choice|multiple answers?|true or false|true/false|fill in the blanks?|short answer|essay|matching|ordering|categorization|numeric|formula)"
    private static let pointsRE = re("^(\\d{1,3}\\s+)?[\\dOIl|]+(\\.\\d+)?\\s*([/Il|]\\s*[\\dOIl|]+(\\.\\d+)?\\s*)?(points?|pts?)(\\s+\\S+){0,5}$")
    private static let typeRE = re("^(.{0,20}(points?|pts?)\\s+)?" + types + "$")
    private static let urlRE = re("^\\S{0,60}\\w{3,}\\.(com|edu|org|net|io|gov|co|dev|app|ca|uk)\\S*")

    static func label(_ raw: String) -> Label? {
        let s = radioRE.stringByReplacingMatches(in: raw, range: NSRange(raw.startIndex..., in: raw), withTemplate: "")
        for (r, strong) in [(strongRE, true), (weakRE, false)] {
            guard let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
                  let k = Range(m.range(at: 1), in: s) else { continue }
            let key = s[k].uppercased()
            let text = Range(m.range(at: 2), in: s).map { String(s[$0]) } ?? ""
            // "3.14" is a number, not option 3.
            if strong, key.first!.isNumber, text.first?.isNumber == true, !s.contains(" ") { return nil }
            if let n = Int(key) { return Label(kind: .number, index: n, strong: strong, text: text) }
            let i = Int(key.unicodeScalars.first!.value) - 64
            return Label(kind: .letter, index: i, strong: strong, text: text)
        }
        return nil
    }

    // MARK: Rows

    /// Joins OCR pieces that sit on the same visual line and are close together ("A." + "Oxygen").
    static func makeRows(_ lines: [OCRLine]) -> [Row] {
        var rows: [Row] = []
        let sorted = lines
            .filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
            .sorted { ($0.rect.minX, $0.rect.minY) < ($1.rect.minX, $1.rect.minY) }
        for l in sorted {
            let i = rows.lastIndex { r in
                let h = min(r.rect.height, l.rect.height)
                let overlap = min(r.rect.maxY, l.rect.maxY) - max(r.rect.minY, l.rect.minY)
                let gap = l.rect.minX - r.rect.maxX
                return h > 0 && overlap >= 0.5 * h && gap >= -h && gap <= 2 * h
            }
            // Never glue a second option onto the first one ("A. yes   B. no").
            if let i, label(l.text)?.strong != true {
                rows[i].text += " " + l.text
                rows[i].rect = rows[i].rect.union(l.rect)
            } else {
                rows.append(Row(text: l.text, rect: l.rect))
            }
        }
        return rows.sorted { ($0.rect.minY, $0.rect.minX) < ($1.rect.minY, $1.rect.minX) }
    }

    // MARK: Option lists

    struct OptionList {
        var kind: Kind
        var strong: Bool
        var rows: [Int]
        var top: CGFloat
        var bottom: CGFloat
        var minX: CGFloat
    }

    static func optionLists(_ rows: [Row], h: CGFloat) -> [OptionList] {
        let labels = rows.map { label($0.text) }
        var out: [OptionList] = []
        for start in rows.indices {
            guard let first = labels[start], first.index == 1 else { continue }
            var picked = [start]
            var index = 1
            while index < 9 {
                let last = rows[picked.last!].rect
                let next = rows.indices.filter { j in
                    guard let l = labels[j], l.kind == first.kind, l.strong == first.strong,
                          // Fast OCR sometimes misses a very short option, so one may be skipped.
                          l.index == index + 1 || (l.strong && l.index == index + 2) else { return false }
                    let r = rows[j].rect
                    let sameLine = l.strong && abs(r.midY - last.midY) < 0.6 * h && r.minX > last.minX
                    let below = r.minY >= last.midY && picked.contains { abs(rows[$0].rect.minX - r.minX) < 2 * h }
                    return (sameLine || below) && r.minY - last.maxY < 20 * h
                }.min { (labels[$0]!.index, rows[$0].rect.minY) < (labels[$1]!.index, rows[$1].rect.minY) }
                guard let next else { break }
                // A new list or question in between means this one has ended.
                let interrupted = rows.indices.contains { j in
                    guard rows[j].rect.minY > last.maxY - 0.3 * h, rows[j].rect.maxY < rows[next].rect.minY + 0.3 * h,
                          abs(rows[j].rect.minX - rows[start].rect.minX) < 12 * h else { return false }
                    if has(headerRE, rows[j].text) { return true }
                    guard let l = labels[j], l.index == 1 else { return false }
                    return l.kind == first.kind || first.kind == .number
                }
                if interrupted { break }
                picked.append(next)
                index = labels[next]!.index
            }
            let strong = picked.allSatisfy { labels[$0]!.strong }
            guard picked.count >= 2, strong || first.kind == .letter || picked.count >= 3 else { continue }
            // "1. What is…?  2. Why…?" is a list of questions, not of options.
            if first.kind == .number {
                let asking = picked.filter { rows[$0].text.hasSuffix("?") }.count
                if asking * 2 >= picked.count { continue }
            }
            let rects = picked.map { rows[$0].rect }
            out.append(OptionList(kind: first.kind, strong: strong, rows: picked, top: rects.map(\.minY).min()!,
                                  bottom: rects.map(\.maxY).max()!, minX: rects.map(\.minX).min()!))
        }
        return out
    }

    // MARK: Crop

    /// Where the page starts below the browser's tabs and address bar.
    private static func pageTop(_ rows: [Row], h: CGFloat, H: CGFloat) -> CGFloat {
        rows.filter { $0.rect.maxY < 0.2 * H && has(urlRE, $0.text) }.map(\.rect.maxY).max().map { $0 + 0.5 * h } ?? 0
    }

    /// The whole page, for context pictures: only the browser bar is left out.
    public static func page(_ lines: [OCRLine], imageSize: CGSize) -> CGRect {
        let rows = makeRows(lines)
        let h = rows.isEmpty ? 0 : max(8, rows.map(\.rect.height).sorted()[rows.count / 2])
        let top = pageTop(rows, h: h, H: imageSize.height)
        return CGRect(x: 0, y: top, width: imageSize.width, height: imageSize.height - top).integral
    }

    /// The rule: only cut where another question clearly begins. When unsure, keep more; Claude is told to answer
    /// the question nearest the middle, so extra page costs little while a missing table or option costs the answer.
    public static func locate(_ lines: [OCRLine], imageSize: CGSize) -> CGRect? {
        let W = imageSize.width, H = imageSize.height
        var rows = makeRows(lines)
        guard !rows.isEmpty else { return nil }
        let h = max(8, rows.map(\.rect.height).sorted()[rows.count / 2])

        // Browser tabs and address bar.
        let pageTop = pageTop(rows, h: h, H: H)
        rows.removeAll { $0.rect.midY < pageTop }

        let allLists = optionLists(rows, h: h)
        let explicit = questionHeaders(rows, h: h)
        // "1 Ana, 2 Ben, 3 Cy" above the real options is a table's id column (or line numbers in code).
        let lists = allLists.filter { a in
            !(a.kind == .number && !a.strong && allLists.contains { b in
                (b.strong || b.kind == .letter) && b.top > a.top && !explicit.contains { $0.minY > a.bottom && $0.minY < b.top }
            })
        }
        let optionRows = Set(lists.flatMap(\.rows))
        // "3. What is…" only counts when the page has no clearer headers.
        let headers = !explicit.isEmpty ? explicit : rows.indices
            .filter { !optionRows.contains($0) && has(numberedStemRE, rows[$0].text) }.map { rows[$0].rect }
        let asks = rows.filter { has(askRE, $0.text) && $0.text.count >= 10 }.map(\.rect)
        guard !(headers.isEmpty && lists.isEmpty && asks.isEmpty) else { return nil }

        var top = pageTop, bottom = H
        if !headers.isEmpty {
            // The question that covers the middle of the window, or else the first one that starts in it.
            let starts = headers.map(\.minY).sorted()
            let start = starts.last { $0 <= H / 2 } ?? starts[0]
            top = start - 0.8 * h
            bottom = starts.first { $0 > start + 2 * h }.map { $0 - 0.3 * h } ?? H
        } else if let mine = lists.min(by: { abs($0.top + $0.bottom - H) < abs($1.top + $1.bottom - H) }) {
            // Between the options of the question above and those of the question below.
            top = lists.map(\.bottom).filter { $0 < mine.top }.max().map { $0 + 0.3 * h } ?? pageTop
            bottom = lists.map(\.top).filter { $0 > mine.bottom }.min().map { $0 - 0.3 * h } ?? H
        }
        top = max(pageTop, top)

        // Leave out a menu on the left, but only if nothing that belongs to a question sits there.
        let edge = 0.18 * W
        let band = rows.map(\.rect).filter { $0.midY > top && $0.midY < bottom }
        let content = band.filter { $0.minX >= edge }.map(\.minX).min() ?? 0
        let key = headers + asks + optionRows.map { rows[$0].rect }
        let menuOnly = band.allSatisfy { $0.minX >= edge || $0.maxX < content - h }
            && !key.contains { $0.midY > top && $0.midY < bottom && $0.minX < edge }
        let left = menuOnly ? max(0, content - 3 * h) : 0
        return CGRect(x: left, y: top, width: W - left, height: bottom - top).integral
    }

    /// Rows that start a question: "Question 3", "#3", "Q3:", or Canvas's "6 | 0 / 1 point | Multiple Choice".
    static func questionHeaders(_ rows: [Row], h: CGFloat) -> [CGRect] {
        let heads = rows.filter { has(headerRE, $0.text) || has(pointsRE, $0.text) || has(typeRE, $0.text) }.map(\.rect)
        // "Question 1, Question 2, Question 3" right under each other is a list of links, not questions.
        return heads.filter { a in
            !heads.contains { b in abs(a.minX - b.minX) < 2 * h && abs(a.midY - b.midY) > 0.8 * h && abs(a.midY - b.midY) < 4 * h }
        }
    }
}
