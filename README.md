# Waydroid Web

Eine lokale Weboberfläche, mit der sich eine Waydroid-Sitzung auf einem Raspberry Pi oder Linux-Rechner im Browser anzeigen und per Touch bedienen lässt. Die Bildübertragung läuft über WayVNC und noVNC; Touch-Eingaben werden über FastAPI und ein virtuelles Linux-Eingabegerät (`uinput`) an Waydroid weitergegeben.

> **Projektstatus:** Früher Entwicklungsstand. Die aktuelle Implementierung ist auf 1920 × 1080 ausgelegt. Automatische Anpassung an Hoch- und Querformat sowie dynamische Auflösungsänderungen sind noch nicht implementiert.

## Funktionen

- Waydroid-Bild im Browser über noVNC anzeigen.
- Browser-Touch-Ereignisse über WebSocket an den Linux-Rechner senden.
- Virtuelles Multi-Touch-Eingabegerät mit bis zu fünf gleichzeitig aktiven Kontakten erstellen.
- Touch- und Bildübertragung getrennt betreiben.
- Browseransicht skaliert das übertragene Bild in den verfügbaren Anzeigebereich.

## Architektur

| Komponente | Aufgabe |
| --- | --- |
| Waydroid | Android-Laufzeit und Android-Anwendungen |
| WayVNC | Erfasst den virtuellen Wayland-Monitor als VNC-Bild |
| websockify | Stellt die VNC-Verbindung als WebSocket bereit |
| noVNC | Zeigt das VNC-Bild im Browser an |
| FastAPI / Uvicorn | Liefert die Weboberfläche und nimmt Touch-WebSocket-Nachrichten entgegen |
| evdev / uinput | Erzeugt ein virtuelles Multi-Touch-Eingabegerät für Linux |

Die Touch-Ereignisse werden über `/ws/touch` übertragen. noVNC verbindet sich separat über `/websockify` mit dem VNC-Server.

## Voraussetzungen

Die aktuelle Entwicklungsumgebung ist ein Raspberry Pi 5 mit Debian und Wayland. Andere Linux-Systeme können funktionieren, benötigen aber eine passende Wayland-/WayVNC-Konfiguration.

Benötigt werden:

- ein laufendes Waydroid-System,
- eine Wayland-Sitzung mit einem verfügbaren virtuellen Monitor (im bisherigen Setup heißt dieser `NOOP-Waydroid`),
- WayVNC,
- websockify,
- `wlr-randr`, `wtype` und `wlrctl` für die virtuelle Monitor- und Fenstersteuerung,
- noVNC mit Dateien unter `/usr/share/novnc`,
- Python 3.13 oder neuer,
- [uv](https://docs.astral.sh/uv/),
- Zugriff auf `/dev/uinput`.

Der Benutzer, unter dem der Python-Server läuft, muss `/dev/uinput` beschreiben dürfen. Das virtuelle Eingabegerät wird beim Start der FastAPI-Anwendung erstellt.

## Installation

Repository klonen und Abhängigkeiten installieren:

```bash
git clone https://github.com/tarannietz-a11y/Waydroid-Web.git
cd Waydroid-Web
uv sync
```

Falls das Projekt bereits lokal vorhanden ist, genügt es, im Projektverzeichnis `uv sync` auszuführen.

## Start

Für den automatisierten Start wird zusätzlich `wtype` benötigt:

```bash
sudo apt install wtype wlrctl
```

Das Skript muss innerhalb der angemeldeten labwc-Sitzung gestartet werden:

```bash
./scripts/waydroid-web.sh start
```

Beim ersten Start ergänzt das Skript vier eigene Tastenkombinationen in
`~/.config/labwc/rc.xml` und legt vorher eine Sicherung der Datei an:

| Tastenkombination | Aktion |
| --- | --- |
| Super + Shift + F12 | Virtuellen Monitor `NOOP-Waydroid` erstellen |
| Super + Shift + F11 | Virtuellen Monitor fokussieren |
| Super + Shift + F8 | Aktives Fenster immer im Vordergrund halten |
| Super + Shift + F9 | Zurück zu `HDMI-A-1` wechseln |
| Super + Shift + F10 | Virtuellen Monitor entfernen |

Danach richtet das Skript die labwc-Tastenkombinationen ein und startet
zuerst den Waydroid-Container sowie die Waydroid-Sitzung. Erst danach wird
der virtuelle Monitor erkannt bzw. angelegt und standardmäßig auf
`1920 × 1080` bei `2560,0` konfiguriert. Anschließend öffnet das Skript
die Waydroid-Oberfläche, setzt sie auf Vollbild und immer in den Vordergrund
und startet erst dann WayVNC, websockify und FastAPI.

Vor dem Start von WayVNC prüft das Skript ausdrücklich, ob
`NOOP-Waydroid` vorhanden ist. Fehlt der Ausgang, wird WayVNC nicht gestartet;
stattdessen zeigt das Skript den Waydroid-Status und die verfügbaren
Wayland-Ausgänge zur Fehlersuche an. `start-services` startet absichtlich
nur die drei Webdienste und setzt voraus, dass der Monitor bereits existiert.

Der erste Start des Waydroid-Containers kann eine sudo-Abfrage auslösen.
Die Weboberfläche ist anschließend unter folgender Adresse erreichbar:

```text
http://<IP-DES-LINUX-RECHNERS>:8000
```

Weitere Befehle:

```bash
./scripts/waydroid-web.sh status          # Status anzeigen
./scripts/waydroid-web.sh stop            # Nur die Webdienste stoppen
./scripts/waydroid-web.sh restart         # Vollständigen Start wiederholen
./scripts/waydroid-web.sh start-services  # Nur die drei Webdienste starten
```

`stop` lässt Waydroid und den virtuellen Monitor absichtlich aktiv. Für die
manuelle Fehlerdiagnose können die drei Webdienste weiterhin einzeln gestartet
werden:

```bash
wayvnc -v -o NOOP-Waydroid 127.0.0.1 5900
websockify --verbose 6080 127.0.0.1:5900
uv run uvicorn main:app --host 0.0.0.0 --port 8000 --log-level debug
```

Optionale Variablen zum Anpassen der Monitorposition und -größe sind in
`scripts/waydroid-web.sh` dokumentiert.

## labwc Touch Fix (optional, Raspberry Pi / LightDM)

labwc 0.20.2 verschiebt bei nativen Touch-Eingaben den globalen Mauszeiger an die Touch-Position. Das Skript `scripts/build-labwc-touchfix.sh` baut eine angepasste labwc-Version, bei der nur diese beiden Cursor-Verschiebungen entfernt sind. Die eigentliche Touch-Weitergabe bleibt bestehen; labwc's Fallback zur Maus-Emulation für Oberflächen ohne native Touch-Unterstützung bleibt unverändert.

Auf Debian/Raspberry Pi OS werden dafür unter anderem die folgenden Pakete benötigt:

```bash
sudo apt install build-essential git meson ninja-build pkg-config \
  libwlroots-0.20-dev libsfdo-dev libxcb-ewmh-dev \
  libxcb-icccm4-dev libinput-dev
```

Danach aus dem Waydroid-Web-Repository ausführen:

```bash
./scripts/build-labwc-touchfix.sh
```

Das Skript lädt den offiziellen labwc-Tag `0.20.2` nach `~/src/labwc-touchfix`, wendet den Patch reproduzierbar an, kompiliert mit standardmäßig zwei parallelen Jobs und installiert nach `~/.local/bin`. Es ersetzt **nicht** `/usr/bin/labwc` und startet oder beendet keine laufende Sitzung.

Um zusätzlich einen eigenen Eintrag für den LightDM-Anmeldebildschirm unter `/usr/share/wayland-sessions/labwc-touchfix.desktop` anzulegen, kann das Skript mit `--register-session` ausgeführt werden:

```bash
./scripts/build-labwc-touchfix.sh --register-session
```

Dafür wird `sudo` benötigt. Beim nächsten Anmelden kann dann **labwc (Touch Fix)** als separate Sitzung ausgewählt werden. Die normale labwc-Sitzung bleibt erhalten. Das Abmelden beendet allerdings die aktuelle grafische Sitzung und damit gegebenenfalls auch darin gestartete Programme.

Optionale Variablen: `LABWC_JOBS=2` legt die Anzahl der Build-Jobs fest; `LABWC_SRC_DIR` ändert den Quellcode-Pfad.

## Konfiguration und aktueller Stand

Die grundlegenden Anzeigeparameter sind derzeit in `main.py` fest eingetragen:

- Auflösung: `1920 × 1080`
- maximale gleichzeitige Touch-Kontakte: `5`
- Name des virtuellen Eingabegeräts: `Waydroid Web Touch`

Die Browseroberfläche und die Touch-Koordinaten verwenden aktuell ebenfalls ein 16:9-Layout und diese feste Auflösung. Änderungen an der Monitor- oder Android-Auflösung müssen deshalb momentan an mehreren Stellen berücksichtigt werden.

Der Touch-WebSocket erlaubt aktuell nur eine aktive Browserverbindung gleichzeitig.

## Sicherheitshinweise

Die aktuelle Entwicklungsfassung hat keine Anmeldung oder Verschlüsselung auf Anwendungsebene. WayVNC wird im obigen Startbeispiel an `127.0.0.1` gebunden; die Weboberfläche und der Websockify-Port sind je nach Netzwerkkonfiguration im lokalen Netzwerk erreichbar.

Nur in einem vertrauenswürdigen Netzwerk verwenden. Die Ports nicht ungeschützt ins Internet weiterleiten.

## Projektstruktur

```text
Waydroid-Web/
├── scripts/
│   ├── build-labwc-touchfix.sh          # Baut labwc mit Touch-Fix
│   ├── configure-labwc-waydroid.sh      # Registriert Monitor-Tastenkombinationen
│   └── waydroid-web.sh                  # Startet Waydroid und Webdienste
├── main.py                      # FastAPI-Server und virtuelles Touch-Gerät
├── pyproject.toml               # Python-Projekt und Abhängigkeiten
├── uv.lock                      # Gesperrte Abhängigkeitsversionen
├── web/
│   └── index.html               # Browseroberfläche, noVNC und Touch-Events
├── touch_probe.py               # Touch-Eingabe-Test
└── touch_test.py                # Touch-Eingabe-Test
```

## Entwicklung

- `main` enthält den stabilen Projektstand.
- `dev` ist der Entwicklungsbranch für neue Funktionen und Tests.

Änderungen zunächst auf `dev` entwickeln und testen. Fertige Änderungen können anschließend nach `main` übernommen werden.

## Lizenz

Noch nicht festgelegt.
