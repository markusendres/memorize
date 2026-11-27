# Gedächtnis-Pfad (iPhone-App)

Bibeltexte in Etappen auswendig lernen, mit Spracherkennung. Native SwiftUI-App für iOS 16 oder neuer.

Enthalten: Johannes 1, Psalm 1, Psalm 23, 1. Korinther 10,13 und 10,31, 2. Timotheus 1,7 · fünf Schwierigkeitsstufen (Lücken, Viele Lücken, Anfangsbuchstaben, Versanfang, Frei) · Etappen mit Fortschritt und Häkchen · „Punkt Punkt Punkt“ deckt das nächste Wort rot auf · „Nochmal sprechen“ nach einem Fehlversuch · Vorlesen mit den iOS-Stimmen · 1-Minuten-Pause mit Signalton · Tippen statt Sprechen.

Die Spracherkennung nutzt Apples Speech-Framework (Deutsch) und läuft, wenn das Gerät es unterstützt, direkt auf dem iPhone.

## Von Windows auf das iPhone: Schritt für Schritt

Für iOS-Apps ist ein Mac nötig. Du brauchst ihn nicht selbst zu besitzen: GitHub baut die App kostenlos auf einem Mac in der Cloud.

### 1. Projekt auf GitHub hochladen
1. Auf github.com ein Konto anlegen (falls nötig) und ein **neues, privates Repository** erstellen, z. B. `gedaechtnispfad`.
2. Den Inhalt dieses Ordners hochladen, **einschließlich des versteckten Ordners `.github`** (darin liegt die Bauanleitung). Am einfachsten mit GitHub Desktop oder `git push`. Beim Hochladen im Browser wird `.github` oft übersehen.
3. Der Branch muss `main` heißen.

### 2. App bauen lassen
1. Im Repository auf **Actions** gehen. Der Lauf „iPhone-App bauen“ startet automatisch nach dem Hochladen (sonst: Lauf auswählen und **Run workflow** drücken).
2. Nach etwa 5 bis 10 Minuten den Lauf öffnen und unten bei **Artifacts** `GedaechtnisPfad-ipa` herunterladen. Die ZIP-Datei enthält `GedaechtnisPfad.ipa`.
3. Wenn der Lauf **rot** wird: Auf den fehlgeschlagenen Schritt „App bauen“ klicken und die Fehlermeldung kopieren, dann lässt sie sich beheben.

### 3. Auf das iPhone installieren
1. Auf dem PC **iTunes** und **iCloud** von apple.com (nicht aus dem Microsoft Store) installieren, damit Windows das iPhone erkennt.
2. **Sideloadly** (sideloadly.io) installieren.
3. Auf dem iPhone: **Einstellungen > Datenschutz & Sicherheit > Entwicklermodus** einschalten (das iPhone startet neu).
4. iPhone per Kabel anschließen, in Sideloadly die `.ipa` hineinziehen, die Apple-ID eingeben und **Start** drücken.
5. Auf dem iPhone: **Einstellungen > Allgemein > VPN & Geräteverwaltung** und dein Entwicklerzertifikat einmal als vertrauenswürdig bestätigen.
6. App öffnen. Beim ersten Sprechen fragt iOS nach Mikrofon und Spracherkennung, beides erlauben.

### Gut zu wissen
- Mit einer **kostenlosen Apple-ID läuft die App 7 Tage**, danach muss sie mit Sideloadly neu installiert werden (der Fortschritt bleibt dabei meist erhalten). Mit dem Apple-Developer-Programm (99 $ pro Jahr) entfällt das, und du kannst die App über TestFlight installieren.
- Kostenlose Apple-IDs dürfen nur wenige selbst installierte Apps gleichzeitig haben. Sideloadly kann die Bundle-ID bei Bedarf ändern.
- Verbessere die Vorlese-Stimme unter **Einstellungen > Bedienungshilfen > Gesprochene Inhalte > Stimmen > Deutsch** (Premium- oder Enhanced-Stimme laden). Sie erscheint danach in der App-Auswahl.

## Projekt anpassen
- Texte und Etappen: `Sources/Texts.swift`
- Auswertung (z. B. die 90-%-Grenze): `Sources/AppModel.swift` in `finish(_:)`, Vergleichslogik in `Sources/Logic.swift`
- Bundle-ID, Name, Berechtigungstexte: `project.yml`

Das Xcode-Projekt wird bei jedem Build mit [XcodeGen](https://github.com/yonaskolb/XcodeGen) aus `project.yml` erzeugt. Auf einem Mac: `brew install xcodegen && xcodegen generate`, dann `GedaechtnisPfad.xcodeproj` in Xcode öffnen.
