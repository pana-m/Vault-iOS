# Vault 6.5 mit LiveContainer

Die Kombi-Variante verwendet direkt das SideStore-Framework und die Intents der offiziellen LiveContainer+SideStore-Nightly 8db9124. Der Build prüft das gesamte Eingabearchiv und die übernommenen Dateien. Vault behält seine eigene Host-ID, Schlüsselbundgruppen und URL-Schemata. Ein Update von Vault übernimmt bestehende Einstellungen.
Bei einer vorhandenen LiveContainer-Kombi in Vault unter Einstellungen → Vault · Signierung „Extern“ wählen. Das öffnet den Dienst für sidestore://. Bei mehreren Installationen entscheidet iOS. Nur in diesem Dienst installierte und dort gelistete Apps können damit erneuert werden. Für die eingebaute Variante „Intern“ wählen. Die Auswahl ändert keine Kurzbefehle und überträgt keine Anmeldedaten.
Dieser Branch integriert den Vault-Katalog in [LiveContainer 3.8.16](https://github.com/LiveContainer/LiveContainer/tree/8db91242de6e8aba139bbb97dcd897dc7ea6294b). Die Basis bleibt auf diesem Commit fixiert. Der ursprüngliche Vault-Code in Native dient als Referenz. Nur VaultKit wird in die SwiftUI-Oberfläche von LiveContainer eingebaut.

## Auf dem iPhone

Die Standard-IPA enthält Vault und LiveContainer. Die optionale Widget-Variante benötigt iOS 17 oder neuer und eine mit signierte Widget-Erweiterung. Beide verwenden dieselbe App-ID de.panam.vaultlc und ersetzen sich gegenseitig. Installiere nur eine davon über deinen üblichen Signierdienst. Nur die Variante mit SideStore im Dateinamen enthält das integrierte SideStore aus https://github.com/LiveContainer/SideStore. Nach der Installation mit Keep All Extensions (Use Main Profile) im integrierten SideStore anmelden, im WLAN mit LocalDevVPN Refresh All ausführen und das Zertifikat in Vault importieren. Für die tägliche Automation in Kurzbefehle die Aktion Refresh All Apps aus Vault wählen. Die Ablaufanzeige bezieht sich nur auf das eingebettete Vault-Profil. Wenn du bereits Vault oder LiveContainer verwendest, lasse die Originale installiert, bis deine Daten gesichert sind. Die privaten Mediatheken werden nicht automatisch importiert. Die LiveContainer-Einrichtung für das Ausführen von Gast-Apps bleibt erforderlich. Hinweise stehen in der [LiveContainer-Dokumentation](https://livecontainer.github.io/docs/faq).

Öffne Entdecken und dann Quellen. Tippe auf das Plus bei einer Quelle oder füge eine HTTPS-Adresse ein. Eine GitHub-Projektadresse lädt bis zu 500 öffentliche Releases mit IPA-Anhängen. Bei fehlenden Metadaten kann Vault weder iOS-Kompatibilität noch Aktualität garantieren. Quellen bereitzustellen bedeutet keine Freigabe ihrer Inhalte. Installiere nur Apps, denen du vertraust und für die du Nutzungsrechte hast.

Über Laden wird die IPA gespeichert und anschließend zur Prüfung vorgelegt. Abbrechen lässt die Datei im Downloadverlauf. Der SHA-256-Wert identifiziert eine Datei. Wenn die Quelle einen Vergleichswert liefert, wird er geprüft. Diese Prüfung und die angezeigten Info.plist-Schlüssel sind keine Sicherheitszertifizierung. Die Kompatibilitätssuche sendet den App-Namen erst nach Antippen an GitHub und sucht offene Meldungen anhand des Titels.

Halte ein App-Symbol gedrückt, um Ordner, Favoriten, Profile, die App-Einstellungen, ein eigenes Bild oder Time Machine zu öffnen. Im Raster kannst du über „App löschen“ deinstallieren und deine Profile behalten. Die Listenansicht enthält das ursprüngliche Kontextmenü, unter anderem zum Deinstallieren. In der Widget-Variante kopierst du über das Kontextmenü die Widget-ID und fügst sie über Widget bearbeiten in den Schnellstart ein. Der Schnellstart öffnet die App in Vault. Eigene Widgets der Gast-Apps werden nicht importiert.

Time Machine speichert einen vorherigen Stand pro lokaler App einschließlich der geschlossenen lokalen Profilordner. Externe und geteilte Ordner, Schlüsselbund, App-Gruppen und Cloud-Daten sind ausgenommen. Die Wiederherstellung ersetzt den aktuellen Stand. Sichere wichtige Daten zusätzlich außerhalb von Vault. Lokale Sicherungen werden mit Vault gelöscht.

Beim Öffnen und bei der Rückkehr in den Vordergrund prüft Vault standardmäßig frühestens nach 15 Minuten erneut. Mitteilungen sind optional. Die Aktualisierung ordnet Apps über ihre Bundle-ID und bei Bedarf die gespeicherte Zuordnung zu. Mehrere installierte Kopien, nicht numerische Versionen und nicht eindeutige Angebote müssen manuell geprüft werden. Der Sammeldownload benötigt die Bestätigung pro Installation.

## Build

Auf macOS mit Xcode 27.2, Homebrew und Git im frischen Checkout dieses Branches ausführen.

```bash
git clone https://github.com/LiveContainer/LiveContainer.git Engine
git -C Engine checkout 8db91242de6e8aba139bbb97dcd897dc7ea6294b
git -C Engine submodule update --init --recursive
export RUNNER_TEMP="$(mktemp -d)"
bash scripts/build.sh
```

Der Workflow erstellt den Katalogtest, die IPA und die optionale Widget-Erweiterung. Das Skript scripts/prepare.py erwartet einen frischen Engine-Ordner. Änderungen am zentralen Quellenverzeichnis sources.json können in der App manuell abgerufen werden. Der Katalogtest läuft auch separat mit Swift unter Linux.

```bash
swiftc VaultKit/Catalog.swift tests/main.swift -o /tmp/vault-check
/tmp/vault-check
```

## Lizenz und Herkunft

Vault mit LiveContainer ist eine modifizierte Fassung unter der GNU AGPL v3. Änderungen vom 26. Dezember 2026 betreffen Navigation, Mediathek, Quellen, Downloads, Updates, Sicherungen und das optionale Widget. Die Urheberhinweise im ursprünglichen LiveContainer-Projekt bleiben erhalten. Siehe LICENSE und den obigen Link zum vollständigen Basiscode. Die Build-Skripte, hinzugefügten Quellen und die Änderungen am Basiscode befinden sich in diesem Branch.
