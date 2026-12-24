#!/usr/bin/env bash
set -Eeuo pipefail

# Registers the labwc actions that the Waydroid-Web launcher triggers through
# wtype. labwc has no general-purpose shell IPC for VirtualOutputAdd.

readonly CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/labwc"
readonly CONFIG_FILE="$CONFIG_DIR/rc.xml"
readonly BEGIN_MARKER="<!-- BEGIN Waydroid-Web managed keybinds -->"
readonly END_MARKER="<!-- END Waydroid-Web managed keybinds -->"
readonly VIRTUAL_OUTPUT="${WAYDROID_WEB_OUTPUT:-NOOP-Waydroid}"
readonly RETURN_OUTPUT="${WAYDROID_WEB_RETURN_OUTPUT:-HDMI-A-1}"

mkdir -p "$CONFIG_DIR"

python3 - "$CONFIG_FILE" "$BEGIN_MARKER" "$END_MARKER" "$VIRTUAL_OUTPUT" "$RETURN_OUTPUT" <<'PY'
from datetime import datetime
from pathlib import Path
import re
import shutil
import sys

path = Path(sys.argv[1])
begin, end = sys.argv[2:4]
virtual_output, return_output = sys.argv[4:6]

if path.exists():
    content = path.read_text(encoding="utf-8")
else:
    content = (
        '<?xml version="1.0"?>\n'
        '<labwc_config>\n'
        '  <keyboard>\n'
        '    <default />\n'
        '  </keyboard>\n'
        '</labwc_config>\n'
    )

has_begin = begin in content
has_end = end in content
if has_begin != has_end:
    raise SystemExit(
        f"Abbruch: Unvollständiger Waydroid-Web-Block in {path}. "
        "Bitte die Konfigurationsdatei prüfen."
    )

if has_begin:
    start = content.index(begin)
    finish = content.index(end, start) + len(end)
    if finish < len(content) and content[finish:finish + 1] == "\n":
        finish += 1
    content = content[:start] + content[finish:]

bindings = [
    ("W-S-F12", [
        ("VirtualOutputAdd", f'output_name="{virtual_output}"'),
    ]),
    ("W-S-F11", [
        ("FocusOutput", f'output="{virtual_output}"'),
    ]),
    ("W-S-F8", [
        ("ToggleAlwaysOnTop", ""),
    ]),
    ("W-S-F9", [
        ("FocusOutput", f'output="{return_output}"'),
    ]),
    ("W-S-F10", [
        ("VirtualOutputRemove", f'output_name="{virtual_output}"'),
    ]),
]

for key, _ in bindings:
    pattern = r'<keybind\b[^>]*\bkey\s*=\s*["\']' + re.escape(key) + r'["\']'
    if re.search(pattern, content, re.IGNORECASE):
        raise SystemExit(
            f"Abbruch: {key} ist außerhalb des Waydroid-Web-Blocks in "
            f"{path} bereits belegt. Bitte den Konflikt zuerst prüfen."
        )

block = [begin]
for key, actions in bindings:
    block.append(f'  <keybind key="{key}">')
    for action, attribute in actions:
        suffix = f" {attribute}" if attribute else ""
        block.append(f'    <action name="{action}"{suffix} />')
    block.append('  </keybind>')
block.append(end)
block_text = "\n".join(block) + "\n"

keyboard_close = re.search(r'</keyboard\s*>', content, re.IGNORECASE)
if keyboard_close:
    content = content[:keyboard_close.start()] + block_text + content[keyboard_close.start():]
else:
    root_close = re.search(r'</labwc_config\s*>', content, re.IGNORECASE)
    if not root_close:
        raise SystemExit(
            f"Abbruch: In {path} wurde kein schließendes </labwc_config> gefunden."
        )
    keyboard = (
        '  <keyboard>\n'
        '    <default />\n'
        + block_text
        + '  </keyboard>\n'
    )
    content = content[:root_close.start()] + keyboard + content[root_close.start():]

if path.exists():
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    backup = path.with_name(path.name + f".backup-{stamp}")
    shutil.copy2(path, backup)
    print(f"Backup: {backup}")

path.write_text(content, encoding="utf-8")
print(f"labwc-Tastenkombinationen aktualisiert: {path}")
PY

labwc_pid="${LABWC_PID:-}"
if [[ -z "$labwc_pid" ]]; then
    labwc_pid="$(pgrep -n -u "$UID" -x labwc || true)"
fi
if [[ -z "$labwc_pid" ]] || ! kill -0 "$labwc_pid" 2>/dev/null; then
    echo "FEHLER: Keine laufende labwc-Instanz zum Neuladen gefunden." >&2
    exit 1
fi
kill -HUP "$labwc_pid"

sleep 0.5
echo "labwc-Konfiguration neu geladen."
echo
echo "Verwendete Tastenkombinationen:"
echo "  Super+Shift+F12: virtuellen Monitor erstellen"
echo "  Super+Shift+F11: virtuellen Monitor fokussieren"
echo "  Super+Shift+F8:  aktives Fenster immer im Vordergrund"
echo "  Super+Shift+F9:  physischen Monitor $RETURN_OUTPUT fokussieren"
echo "  Super+Shift+F10: virtuellen Monitor entfernen"
