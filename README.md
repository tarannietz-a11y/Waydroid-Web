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

Die drei Dienste werden aktuell separat gestartet. Dafür drei Terminals auf dem Linux-Rechner verwenden.

**Terminal 1 – WayVNC**

Erfasst den virtuellen Monitor und stellt den VNC-Server lokal auf Port 5900 bereit:

```bash
wayvnc -v -o NOOP-Waydroid 127.0.0.1 5900
```

Passe `NOOP-Waydroid` an, falls dein virtueller Monitor einen anderen Namen hat.

**Terminal 2 – Websockify**

Leitet die Browser-WebSocket-Verbindung zum lokalen VNC-Server weiter:

```bash
websockify --verbose 6080 127.0.0.1:5900
```

**Terminal 3 – Waydroid Web**

```bash
uv run uvicorn main:app --host 0.0.0.0 --port 8000
```

Anschließend die Weboberfläche im Browser öffnen:

```text
http://<IP-DES-LINUX-RECHNERS>:8000
```

Beispiel im lokalen Netzwerk: `http://192.168.178.41:8000`.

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
├── main.py             # FastAPI-Server und virtuelles Touch-Gerät
├── pyproject.toml      # Python-Projekt und Abhängigkeiten
├── uv.lock             # Gesperrte Abhängigkeitsversionen
├── web/
│   └── index.html      # Browseroberfläche, noVNC und Touch-Events
├── touch_probe.py      # Touch-Eingabe-Test
└── touch_test.py       # Touch-Eingabe-Test
```

## Entwicklung

- `main` enthält den stabilen Projektstand.
- `dev` ist der Entwicklungsbranch für neue Funktionen und Tests.

Änderungen zunächst auf `dev` entwickeln und testen. Fertige Änderungen können anschließend nach `main` übernommen werden.

## Lizenz

Noch nicht festgelegt.
