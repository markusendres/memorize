import Foundation
import Speech
import AVFoundation

/// Spracherkennung mit Apples Speech-Framework (Deutsch, wenn möglich direkt auf dem Gerät).
/// Alle Rückmeldungen kommen auf dem Hauptthread.
final class SpeechRecognizer {
    /// Laufender Zwischenstand des gesamten erkannten Textes.
    var onPartial: ((String) -> Void)?
    /// Ende der Aufnahme: kompletter Text und ggf. eine Fehlermeldung.
    var onFinished: ((String, String?) -> Void)?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "de-DE"))
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    private var committed = ""      // Text bereits beendeter Teil-Sitzungen
    private var current = ""        // Text der laufenden Teil-Sitzung
    private var wantRunning = false
    private var finished = true
    private var sessionID = 0
    private var contextual: [String] = []
    private var taskStarted = Date()
    private var quickFails = 0

    // MARK: Start

    func start(contextual: [String]) {
        self.contextual = contextual
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard status == .authorized else {
                    self.onFinished?("", "Spracherkennung ist nicht erlaubt. Prüfe Einstellungen > Gedächtnis-Pfad.")
                    return
                }
                AVAudioSession.sharedInstance().requestRecordPermission { granted in
                    DispatchQueue.main.async {
                        guard granted else {
                            self.onFinished?("", "Das Mikrofon ist nicht erlaubt. Prüfe Einstellungen > Gedächtnis-Pfad.")
                            return
                        }
                        self.begin()
                    }
                }
            }
        }
    }

    private func begin() {
        guard let recognizer = recognizer, recognizer.isAvailable else {
            onFinished?("", "Die Spracherkennung ist gerade nicht verfügbar.")
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: [.duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            onFinished?("", "Der Ton konnte nicht gestartet werden.")
            return
        }

        sessionID += 1
        finished = false
        wantRunning = true
        committed = ""
        current = ""
        quickFails = 0

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let self = self else { return }
            self.lock.lock()
            let req = self.request
            self.lock.unlock()
            req?.append(buffer)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            wantRunning = false
            finished = true
            teardown()
            onFinished?("", "Das Mikrofon konnte nicht gestartet werden.")
            return
        }
        startTask()
    }

    /// Startet eine neue Erkennungs-Sitzung. Wird bei einem Abbruch (Stille, Zeitlimit) automatisch wiederholt.
    private func startTask() {
        guard let recognizer = recognizer else { return }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        req.contextualStrings = contextual
        req.addsPunctuation = false
        if recognizer.supportsOnDeviceRecognition {
            req.requiresOnDeviceRecognition = true
        }
        lock.lock()
        request = req
        lock.unlock()
        taskStarted = Date()
        let id = sessionID
        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async {
                self?.handle(result: result, error: error, request: req, session: id)
            }
        }
    }

    private func handle(result: SFSpeechRecognitionResult?, error: Error?,
                        request req: SFSpeechAudioBufferRecognitionRequest, session id: Int) {
        guard id == sessionID, !finished else { return }
        lock.lock()
        let isCurrent = (request === req)
        lock.unlock()
        guard isCurrent else { return }

        if let r = result {
            current = r.bestTranscription.formattedString
            publish()
        }
        let ended = (error != nil) || (result?.isFinal ?? false)
        guard ended else { return }

        if wantRunning {
            // Von selbst beendet: Text sichern und neu starten, bis der Nutzer "Fertig" tippt.
            committed = join(committed, current)
            current = ""
            quickFails = Date().timeIntervalSince(taskStarted) < 1.0 ? quickFails + 1 : 0
            if quickFails >= 4 {
                wantRunning = false
                finish(error: "Die Aufnahme bricht immer wieder ab. Versuch es nochmal oder tippe den Text.")
            } else {
                startTask()
            }
        } else {
            finish(error: nil)
        }
    }

    // MARK: Ende

    /// "Fertig": Aufnahme beenden und den Text auswerten lassen.
    func stop() {
        guard wantRunning else { return }
        wantRunning = false
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        lock.lock()
        let req = request
        lock.unlock()
        req?.endAudio()
        let id = sessionID
        // Falls das letzte Ergebnis nicht mehr kommt, nach kurzer Zeit trotzdem abschließen.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self = self, self.sessionID == id else { return }
            self.finish(error: nil)
        }
    }

    /// Sofort abbrechen, ohne Rückmeldung (z. B. beim Wechsel der Stufe).
    func cancel() {
        guard !finished else { return }
        wantRunning = false
        finished = true
        teardown()
    }

    private func finish(error: String?) {
        guard !finished else { return }
        finished = true
        wantRunning = false
        teardown()
        onFinished?(join(committed, current), error)
    }

    private func teardown() {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        task?.cancel()
        task = nil
        lock.lock()
        request = nil
        lock.unlock()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func publish() {
        onPartial?(join(committed, current))
    }

    private func join(_ a: String, _ b: String) -> String {
        if a.isEmpty { return b }
        if b.isEmpty { return a }
        return a + " " + b
    }
}
