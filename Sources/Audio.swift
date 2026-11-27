import Foundation
import AVFoundation
import UIKit

/// Vorlesen mit den Stimmen von iOS.
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    private let synth = AVSpeechSynthesizer()
    private var remaining: [AVSpeechUtterance] = []
    /// Wird aufgerufen, wenn alles vorgelesen wurde.
    var onFinished: (() -> Void)?

    override init() {
        super.init()
        synth.delegate = self
    }

    /// Deutsche Stimmen, die besten (Premium, Enhanced) zuerst.
    static func germanVoices() -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("de") }
            .sorted { $0.quality.rawValue > $1.quality.rawValue }
    }

    static func qualityLabel(_ v: AVSpeechSynthesisVoice) -> String {
        switch v.quality {
        case .premium: return "Premium"
        case .enhanced: return "Verbessert"
        default: return "Standard"
        }
    }

    func speak(_ parts: [String], voiceID: String) {
        stop()
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [])
        try? session.setActive(true)
        for part in parts {
            let u = AVSpeechUtterance(string: part)
            u.voice = AVSpeechSynthesisVoice(identifier: voiceID) ?? AVSpeechSynthesisVoice(language: "de-DE")
            u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.95
            u.postUtteranceDelay = 0.3
            remaining.append(u)
        }
        for u in remaining { synth.speak(u) }
    }

    func stop() {
        remaining.removeAll()
        if synth.isSpeaking || synth.isPaused {
            synth.stopSpeaking(at: .immediate)
        }
    }

    private func done(_ u: AVSpeechUtterance) {
        guard let idx = remaining.firstIndex(where: { $0 === u }) else { return }
        remaining.remove(at: idx)
        if remaining.isEmpty {
            DispatchQueue.main.async { self.onFinished?() }
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        done(utterance)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        done(utterance)
    }
}

/// Sanftes Doppel-Piepsen am Ende der Pause, selbst erzeugt (kein Sound-File nötig).
enum Beep {
    private static var player: AVAudioPlayer?

    static func play() {
        let rate = 44100
        let total = rate  // 1 Sekunde
        var samples = [Int16](repeating: 0, count: total)
        let tones: [(freq: Double, start: Double)] = [(659.0, 0.0), (784.0, 0.45)]
        for i in 0..<total {
            let t = Double(i) / Double(rate)
            var s = 0.0
            for tone in tones {
                let local = t - tone.start
                if local >= 0 && local < 0.5 {
                    let attack = min(1.0, local / 0.06)
                    let env = attack * exp(-5.0 * local)
                    s += sin(2.0 * Double.pi * tone.freq * local) * env * 0.35
                }
            }
            samples[i] = Int16(max(-1.0, min(1.0, s)) * 32000.0)
        }

        var data = Data()
        func put32(_ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { data.append(contentsOf: $0) } }
        func put16(_ v: UInt16) { var x = v.littleEndian; withUnsafeBytes(of: &x) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8)); put32(UInt32(36 + total * 2))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8)); put32(16); put16(1); put16(1)
        put32(UInt32(rate)); put32(UInt32(rate * 2)); put16(2); put16(16)
        data.append(contentsOf: Array("data".utf8)); put32(UInt32(total * 2))
        for s in samples { put16(UInt16(bitPattern: s)) }

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        player = try? AVAudioPlayer(data: data)
        player?.volume = 0.8
        player?.play()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}
