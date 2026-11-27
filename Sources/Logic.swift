import Foundation

// MARK: - Datenmodelle

struct Verse {
    let number: Int
    let text: String
}

struct StageRange {
    let from: Int
    let to: Int
}

struct BibleText: Identifiable {
    let id: String
    let name: String
    let verses: [Verse]
    let stages: [StageRange]

    func text(_ number: Int) -> String {
        verses.first { $0.number == number }?.text ?? ""
    }
}

/// Ein Wort des Lerntexts.
struct Word {
    let display: String   // wie angezeigt, mit Satzzeichen
    let norm: String      // klein, ohne Satzzeichen, zum Vergleichen
    let verse: Int
    let first: Bool       // erstes Wort des Verses
}

// MARK: - Textvergleich (Port der Webseiten-Logik)

enum Matching {
    private static let allowed = Set("abcdefghijklmnopqrstuvwxyzäöüß")

    /// Klein schreiben, alles außer Buchstaben wird zum Trenner, Apostrophe verschwinden.
    static func norm(_ s: String) -> [String] {
        var buf = ""
        for ch in s.lowercased() {
            if ch == "\u{2019}" || ch == "'" { continue }
            buf.append(allowed.contains(ch) ? ch : " ")
        }
        return buf.split(separator: " ").map(String.init)
    }

    /// Wie `norm`, aber "..." oder "…" (so schreibt manche Erkennung "Punkt Punkt Punkt") zählt als Befehl.
    static func recNorm(_ s: String) -> [String] {
        var t = s.replacingOccurrences(of: "…", with: " punkt punkt punkt ")
        t = t.replacingOccurrences(of: "\\.\\s*\\.\\s*\\.[\\s.]*", with: " punkt punkt punkt ", options: .regularExpression)
        return norm(t)
    }

    static func lev(_ a: [Character], _ b: [Character]) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        for i in 1...a.count {
            var cur = [Int](repeating: 0, count: b.count + 1)
            cur[0] = i
            for j in 1...b.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            prev = cur
        }
        return prev[b.count]
    }

    /// Wörter gelten als gleich, wenn sie identisch sind oder bei längeren Wörtern nur wenig abweichen.
    static func similar(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let ac = Array(a)
        guard ac.count > 3 else { return false }
        return lev(ac, Array(b)) <= (ac.count > 7 ? 2 : 1)
    }

    static func isPunkt(_ t: String) -> Bool { t == "punkt" || t == "punkte" }

    /// Entfernt dreimal "Punkt" und merkt sich, vor welchem gesprochenen Wort der Befehl kam.
    static func parseCmd(_ rec: [String]) -> (out: [String], hintAt: [Int]) {
        var out = [String]()
        var hintAt = [Int]()
        var i = 0
        while i < rec.count {
            if i + 2 < rec.count, isPunkt(rec[i]), isPunkt(rec[i + 1]), isPunkt(rec[i + 2]) {
                hintAt.append(out.count)
                i += 3
                continue
            }
            out.append(rec[i])
            i += 1
        }
        return (out, hintAt)
    }

    /// Ergebnis je Wort: 1 = richtig, 0 = fehlt, 2 = per "Punkt Punkt Punkt" aufgedeckt, nil = noch offen (nur live).
    static func evaluate(words: [String], given: (Int) -> Bool, rec recIn: [String], live: Bool) -> [Int?] {
        let pc = parseCmd(recIn)
        var hintAt = pc.hintAt
        let rec = pc.out
        var p = 0
        var last = -1
        var r = [Int?]()
        for i in 0..<words.count {
            if given(i) {
                r.append(1)
                continue
            }
            var f = -1
            let upper = min(p + 4, rec.count)
            if p < upper {
                for j in p..<upper where similar(words[i], rec[j]) {
                    f = j
                    break
                }
            }
            // Jeder Befehl deckt ein weiteres Wort auf, in der Reihenfolge der Befehle.
            if let h = hintAt.first, h <= (f >= 0 ? f : p + 4) {
                hintAt.removeFirst()
                r.append(2)
                last = i
                continue
            }
            if f >= 0 {
                r.append(1)
                p = f + 1
                last = i
            } else {
                r.append(0)
            }
        }
        if live {
            var i = last + 1
            while i < r.count {
                if !given(i) { r[i] = nil }
                i += 1
            }
        }
        return r
    }

    /// Zufällige Lücken: pro Dreiergruppe `k` Wörter.
    static func genGaps(count n: Int, perThree k: Int) -> [Bool] {
        var g = [Bool](repeating: false, count: n)
        var i = 0
        while i < n {
            var idx = Array(i..<min(i + 3, n))
            idx.shuffle()
            for j in idx.prefix(k) { g[j] = true }
            i += 3
        }
        return g
    }
}
