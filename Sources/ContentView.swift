import SwiftUI

@main
struct GedaechtnisPfadApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

// MARK: - Umbrechendes Layout

struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowH: CGFloat = 0
        var width: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x > 0 && x + sz.width > maxW {
                y += rowH + lineSpacing
                x = 0
                rowH = 0
            }
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
            width = max(width, x - spacing)
        }
        return CGSize(width: width, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + sz.width > bounds.maxX {
                y += rowH + lineSpacing
                x = bounds.minX
                rowH = 0
            }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
        }
    }
}

// MARK: - Bausteine

struct HLine: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

/// Ein Wort. Verdeckte Wörter reservieren ihre echte Breite, damit der Text beim Sprechen nicht springt.
struct WordCell: View {
    let word: String
    let kind: CellKind

    var body: some View {
        switch kind {
        case .plain:
            Text(word)
        case .ok:
            Text(word).foregroundColor(.green).fontWeight(.semibold)
        case .badWord:
            Text(word).foregroundColor(.red)
        case .hidden(let h):
            placeholder(h, color: .secondary)
        case .badBlank(let h):
            placeholder(h, color: .red)
        }
    }

    private func placeholder(_ h: String, color: Color) -> some View {
        Text(word)
            .opacity(0)
            .overlay(alignment: .leading) {
                Text(h == "·" ? "" : h)
                    .foregroundColor(color)
                    .lineLimit(1)
                    .fixedSize()
            }
            .overlay(alignment: .bottom) {
                if h == "·" {
                    HLine()
                        .stroke(Color.secondary.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [2, 3]))
                        .frame(height: 2)
                }
            }
    }
}

struct Chip: View {
    let title: String
    let selected: Bool
    var done = false
    var doneFill = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if done && !doneFill { Text("✓").foregroundColor(selected ? .white : .green).fontWeight(.bold) }
                Text(doneFill ? "✓ " + title : title)
            }
            .font(.subheadline)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundColor(selected || doneFill ? .white : .primary)
            .background(
                Capsule().fill(doneFill ? Color.green : (selected ? Color.accentColor : Color(.secondarySystemBackground)))
            )
            .overlay(
                Capsule().stroke(selected && doneFill ? Color.primary : Color.clear, lineWidth: 2).padding(-3)
            )
        }
        .buttonStyle(.plain)
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.caption)
            .foregroundColor(.secondary)
    }
}

// MARK: - Hauptansicht

struct ContentView: View {
    @StateObject private var m = AppModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Gedächtnis-Pfad")
                    .font(.system(size: 26, weight: .semibold, design: .serif))
                Text("Bibeltexte in Etappen auswendig lernen")
                    .font(.footnote)
                    .foregroundColor(.secondary)

                SectionLabel(text: "Text")
                FlowLayout(spacing: 6, lineSpacing: 8) {
                    ForEach(allTexts) { t in
                        Chip(title: t.name, selected: t.id == m.textID, doneFill: m.isTextDone(t.id)) {
                            m.selectText(t.id)
                        }
                    }
                }

                SectionLabel(text: "Etappe")
                FlowLayout(spacing: 6, lineSpacing: 8) {
                    ForEach(m.currentText.stages.indices, id: \.self) { i in
                        let r = m.currentText.stages[i]
                        Chip(title: r.from == r.to ? "\(r.from)" : "\(r.from)–\(r.to)",
                             selected: i == m.stageIndex, done: m.isStageDone(i)) {
                            m.selectStage(i)
                        }
                    }
                }

                SectionLabel(text: "Schwierigkeit")
                FlowLayout(spacing: 6, lineSpacing: 8) {
                    ForEach(AppModel.levels.indices, id: \.self) { l in
                        Chip(title: AppModel.levels[l], selected: l == m.prog.level, done: m.isLevelDone(l)) {
                            m.selectLevel(l)
                        }
                    }
                }

                card
                controls
                voicePicker

                if !m.message.isEmpty {
                    Text(m.message)
                        .font(.body.weight(.semibold))
                        .foregroundColor(m.messageOK == true ? .green : .primary)
                }

                Text("Der Text bleibt verdeckt, bis du ihn sprichst: Richtige Wörter erscheinen grün, fehlende bleiben als Lücke (rot) – erst „Aufdecken“ zeigt alles. Verszahlen musst du nicht mitsprechen. Sagst du „Punkt Punkt Punkt“, wird das nächste Wort rot aufgedeckt und zählt als Fehler. Ab 90 % gilt eine Stufe als bestanden.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(16)
        }
        .sheet(isPresented: $m.showTyping) { typingSheet }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: m.infoLine)
            FlowLayout(spacing: 5, lineSpacing: 10) {
                ForEach(m.words.indices, id: \.self) { i in
                    HStack(alignment: .top, spacing: 1) {
                        if m.words[i].first {
                            Text("\(m.words[i].verse)")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(.accentColor)
                        }
                        WordCell(word: m.words[i].display, kind: m.kind(i))
                    }
                }
            }
            .font(.system(size: 20, design: .serif))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemBackground)))
    }

    private var controls: some View {
        VStack(spacing: 10) {
            Button {
                m.micTapped()
            } label: {
                Text(m.listening ? "⏹ Fertig" : "🎤 Sprechen")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .tint(m.listening ? .red : .accentColor)
            .controlSize(.large)

            FlowLayout(spacing: 8, lineSpacing: 8) {
                small("Aufdecken") { m.peek() }
                small("Neu") { m.reset() }
                if m.showsGapButton { small("🎲 Neue Lücken") { m.newGaps() } }
                small(m.prog.cum ? "Nur diese Etappe" : "Mit früheren Etappen") { m.toggleCum() }
                if m.showRetry {
                    small("🔁 Nochmal sprechen") { m.micTapped() }
                    small("Trotzdem richtig") { m.forcePass() }
                }
                small("Tippen statt sprechen") {
                    m.cancelListening()
                    m.showTyping = true
                }
                small(m.pauseLabel.map { "⏸ \($0) · Abbrechen" } ?? "⏸ 1 Min. Pause") { m.togglePause() }
                small(m.speaking ? "⏹ Vorlesen stoppen" : "🔊 Vorlesen") { m.readAloud() }
            }
        }
    }

    private func small(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.bordered)
            .controlSize(.regular)
    }

    @ViewBuilder
    private var voicePicker: some View {
        if !m.voices.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                SectionLabel(text: "Stimme zum Vorlesen")
                Picker("Stimme", selection: $m.voiceID) {
                    ForEach(m.voices, id: \.identifier) { v in
                        Text("\(v.name) · \(Speaker.qualityLabel(v))").tag(v.identifier)
                    }
                }
                .pickerStyle(.menu)
            }
        }
    }

    private var typingSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                Text("Tippe oder diktiere den Text mit dem Mikrofon der Tastatur.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                TextEditor(text: $m.typed)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.4)))
            }
            .padding(16)
            .navigationTitle("Text eingeben")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { m.showTyping = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Prüfen") { m.checkTyped() }
                }
            }
        }
    }
}
