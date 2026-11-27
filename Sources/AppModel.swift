import SwiftUI
import UIKit

/// Gespeicherter Fortschritt pro Text.
struct SavedProgress: Codable {
    var stage = 0
    var level = 4
    var cum = false
    var done: Set<String> = []   // "etappe-stufe"
}

enum CellKind {
    case plain
    case ok
    case badWord
    case hidden(String)
    case badBlank(String)
}

final class AppModel: ObservableObject {
    static let levels = ["Lücken", "Viele Lücken", "Anfangsbuchstaben", "Versanfang", "Frei"]
    static let freeLevel = 4

    // Auswahl und Fortschritt
    @Published var textID: String
    @Published var prog = SavedProgress()

    // Lerntext
    @Published var words: [Word] = []
    @Published var gaps: [Bool] = []
    @Published var res: [Int?]? = nil
    @Published var revealed = false

    // Anzeige
    @Published var message = ""
    @Published var messageOK: Bool? = nil
    @Published var showRetry = false
    @Published var listening = false
    @Published var speaking = false
    @Published var pauseLabel: String? = nil
    @Published var showTyping = false
    @Published var typed = ""
    @Published var voiceID: String {
        didSet { UserDefaults.standard.set(voiceID, forKey: "gp_voice") }
    }

    let voices = Speaker.germanVoices()

    private let speech = SpeechRecognizer()
    private let speaker = Speaker()
    private var lastRec: [String] = []
    private var pauseEnd = Date()
    private var pauseTimer: Timer?

    init() {
        let saved = UserDefaults.standard.string(forKey: "gp_text") ?? ""
        textID = allTexts.contains { $0.id == saved } ? saved : allTexts[0].id
        let savedVoice = UserDefaults.standard.string(forKey: "gp_voice") ?? ""
        let list = Speaker.germanVoices()
        voiceID = list.contains { $0.identifier == savedVoice } ? savedVoice : (list.first?.identifier ?? "")

        prog = AppModel.load(textID)
        prog.level = AppModel.freeLevel

        speech.onPartial = { [weak self] text in self?.handlePartial(text) }
        speech.onFinished = { [weak self] text, error in self?.handleFinished(text, error) }
        speaker.onFinished = { [weak self] in self?.speaking = false }
        rebuild()
    }

    // MARK: - Abgeleitete Werte

    var currentText: BibleText { allTexts.first { $0.id == textID } ?? allTexts[0] }

    var stageIndex: Int { min(prog.stage, currentText.stages.count - 1) }

    var infoLine: String {
        let t = currentText
        let r = t.stages[stageIndex]
        let from = prog.cum ? t.stages[0].from : r.from
        return "\(t.name) · Etappe \(stageIndex + 1) von \(t.stages.count) · Verse \(from)–\(r.to) · \(AppModel.levels[prog.level])"
    }

    var showsGapButton: Bool { prog.level <= 1 }

    func isTextDone(_ id: String) -> Bool {
        guard let t = allTexts.first(where: { $0.id == id }) else { return false }
        let p = (id == textID) ? prog : AppModel.load(id)
        return t.stages.indices.allSatisfy { p.done.contains("\($0)-\(AppModel.freeLevel)") }
    }

    func isStageDone(_ i: Int) -> Bool { prog.done.contains("\(i)-\(AppModel.freeLevel)") }
    func isLevelDone(_ l: Int) -> Bool { prog.done.contains("\(stageIndex)-\(l)") }

    // MARK: - Speichern

    private static func key(_ id: String) -> String { "gp_swift_" + id }

    static func load(_ id: String) -> SavedProgress {
        guard let d = UserDefaults.standard.data(forKey: key(id)),
              let p = try? JSONDecoder().decode(SavedProgress.self, from: d) else { return SavedProgress() }
        return p
    }

    private func save() {
        if let d = try? JSONEncoder().encode(prog) {
            UserDefaults.standard.set(d, forKey: AppModel.key(textID))
        }
    }

    // MARK: - Aufbau des Lerntextes

    func rebuild() {
        speaker.stop()
        speaking = false
        let t = currentText
        let r = t.stages[stageIndex]
        let from = prog.cum ? t.stages[0].from : r.from
        var list = [Word]()
        for v in from...r.to {
            var first = true
            for w in t.text(v).split(whereSeparator: { $0.isWhitespace }) {
                let display = String(w)
                let n = Matching.norm(display).joined()
                if n.isEmpty { continue }
                list.append(Word(display: display, norm: n, verse: v, first: first))
                first = false
            }
        }
        words = list
        gaps = Matching.genGaps(count: list.count, perThree: gapCount)
        resetResult()
    }

    private var gapCount: Int { prog.level == 1 ? 2 : 1 }

    private func resetResult() {
        res = nil
        revealed = false
        lastRec = []
        message = ""
        messageOK = nil
        showRetry = false
    }

    private func given(_ i: Int) -> Bool { prog.level == 3 && words[i].first }

    private func evaluate(_ rec: [String], live: Bool) -> [Int?] {
        Matching.evaluate(words: words.map { $0.norm }, given: { self.given($0) }, rec: rec, live: live)
    }

    // MARK: - Anzeige einer Zelle

    private func blank(_ i: Int) -> String {
        String(repeating: "_", count: max(3, words[i].norm.count))
    }

    private func hint(_ i: Int) -> String {
        let w = words[i].display
        switch prog.level {
        case 0, 1: return gaps[i] ? blank(i) : w
        case 2: return String(w.prefix(1)) + "…"
        case 3: return words[i].first ? w : "·"
        default: return "·"
        }
    }

    func kind(_ i: Int) -> CellKind {
        let w = words[i].display
        if revealed {
            if let rs = res, let r = rs[i] {
                if r == 1 { return .ok }
                if r == 0 || r == 2 { return .badWord }
            }
            return .plain
        }
        if let rs = res, let r = rs[i] {
            if r == 1 { return .ok }
            if r == 0 { return .badBlank(hint(i) == w ? blank(i) : hint(i)) }
            if r == 2 { return .badWord }
        }
        let h = hint(i)
        return h == w ? .plain : .hidden(h)
    }

    // MARK: - Auswahl

    func selectText(_ id: String) {
        guard id != textID else { return }
        cancelListening()
        save()
        textID = id
        UserDefaults.standard.set(id, forKey: "gp_text")
        prog = AppModel.load(id)
        prog.level = AppModel.freeLevel
        rebuild()
    }

    func selectStage(_ i: Int) {
        cancelListening()
        prog.stage = i
        prog.level = AppModel.freeLevel
        save()
        rebuild()
    }

    func selectLevel(_ l: Int) {
        cancelListening()
        prog.level = l
        save()
        rebuild()
    }

    func toggleCum() {
        cancelListening()
        prog.cum.toggle()
        save()
        rebuild()
    }

    func newGaps() {
        cancelListening()
        gaps = Matching.genGaps(count: words.count, perThree: gapCount)
        resetResult()
    }

    func reset() {
        cancelListening()
        rebuild()
    }

    func peek() {
        cancelListening()
        revealed.toggle()
    }

    // MARK: - Sprechen

    func micTapped() {
        if listening {
            speech.stop()
            return
        }
        speaker.stop()
        speaking = false
        stopPause()
        resetResult()
        message = "Ich höre zu …"
        listening = true
        UIApplication.shared.isIdleTimerDisabled = true
        let trim = CharacterSet.punctuationCharacters.union(.symbols)
        var seen = Set<String>()
        var ctx = [String]()
        for w in words {
            let s = w.display.trimmingCharacters(in: trim)
            if !s.isEmpty && seen.insert(s).inserted { ctx.append(s) }
        }
        speech.start(contextual: Array(ctx.prefix(100)))
    }

    /// Aufnahme sofort beenden, ohne auszuwerten.
    func cancelListening() {
        guard listening else { return }
        speech.cancel()
        listening = false
        lastRec = []
        message = ""
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func handlePartial(_ text: String) {
        guard listening else { return }
        lastRec = Matching.recNorm(text)
        res = evaluate(lastRec, live: true)
    }

    private func handleFinished(_ text: String, _ error: String?) {
        guard listening else { return }
        listening = false
        UIApplication.shared.isIdleTimerDisabled = false
        let rec = Matching.recNorm(text)
        if rec.isEmpty {
            res = nil
            message = error ?? "Nichts erkannt. Tippe nochmal auf „Sprechen“."
            messageOK = nil
            showRetry = true
            return
        }
        finish(rec)
        if let error = error { message += " " + error }
    }

    /// Auswertung: ab 90 % der abgefragten Wörter gilt die Stufe als bestanden.
    func finish(_ rec: [String]) {
        let r = evaluate(rec, live: false)
        res = r
        revealed = false
        var total = 0
        var ok = 0
        for (i, v) in r.enumerated() where !given(i) {
            total += 1
            if v == 1 { ok += 1 }
        }
        let pct = Int((Double(ok) / Double(max(1, total)) * 100).rounded())
        if pct >= 90 {
            prog.done.insert("\(stageIndex)-\(prog.level)")
            save()
            message = "✓ \(pct) % – bestanden!"
            messageOK = true
            showRetry = false
        } else {
            message = "\(pct) % – rote Lücken fehlten. Sprich es einfach nochmal – klappt es im zweiten Anlauf, zählt es als bestanden."
            messageOK = nil
            showRetry = true
        }
    }

    func forcePass() {
        cancelListening()
        prog.done.insert("\(stageIndex)-\(prog.level)")
        save()
        message = "✓ Als bestanden gewertet."
        messageOK = true
        showRetry = false
    }

    func checkTyped() {
        cancelListening()
        let rec = Matching.recNorm(typed)
        showTyping = false
        if !rec.isEmpty { finish(rec) }
    }

    // MARK: - Vorlesen

    func readAloud() {
        if speaking {
            speaker.stop()
            speaking = false
            return
        }
        cancelListening()
        stopPause()
        let t = currentText
        let r = t.stages[stageIndex]
        let from = prog.cum ? t.stages[0].from : r.from
        let parts = (from...r.to).map { t.text($0) }
        speaking = true
        speaker.speak(parts, voiceID: voiceID)
    }

    // MARK: - Pause

    func togglePause() {
        if pauseTimer != nil {
            stopPause()
            return
        }
        cancelListening()
        speaker.stop()
        speaking = false
        pauseEnd = Date().addingTimeInterval(60)
        UIApplication.shared.isIdleTimerDisabled = true
        tick()
        pauseTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    private func tick() {
        let left = Int(ceil(pauseEnd.timeIntervalSinceNow))
        if left <= 0 {
            stopPause()
            Beep.play()
            message = "Pause vorbei – weiter geht’s."
            messageOK = nil
            return
        }
        pauseLabel = String(format: "%d:%02d", left / 60, left % 60)
    }

    private func stopPause() {
        pauseTimer?.invalidate()
        pauseTimer = nil
        pauseLabel = nil
        if !listening { UIApplication.shared.isIdleTimerDisabled = false }
    }
}
