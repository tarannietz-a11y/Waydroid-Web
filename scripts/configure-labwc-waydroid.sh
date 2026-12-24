#!/usr/bin/env bash
set -Eeuo pipefail

# Registers the labwc actions that the Waydroid-Web launcher triggers through
# wtype. labwc has no general-purpose shell IPC for VirtualOutputAdd.

readonly CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/labwc"
readonly CONFIG_FILE="$CONFIG_DIR/rc.xml"
readonly BEGIN_MARKER="<!-- BEGIN Waydroid-Web managed keybinds -->"
readonly END_MARKER="<!-- END Waydroid-Web managed keybinds -->"

mkdir -p "$CONFIG_DIR"

python3 - "$CONFIG_FILE" "$BEGIN_MARKER" "$END_MARKER" <<'PY'
from datetime import datetime
from pathlib import Path
import re
import shutil
import sys

path = Path(sys.argv[1])
begin, end = sys.argv[2:4]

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

if begin in content and end in content:
    print(f"labwc-Tastenkombinationen bereits eingerichtet: {path}")
    raise SystemExit(0)

bindings = [
    ("W-S-F12", "VirtualOutputAdd", 'output_name="NOOP-Waydroid"'),
    ("W-S-F11", "FocusOutput", 'output="NOOP-Waydroid"'),
    ("W-S-F9", "FocusOutput", 'output="HDMI-A-1"'),
    ("W-S-F10", "VirtualOutputRemove", 'output_name="NOOP-Waydroid"'),
]

for key, _, _ in bindings:
    pattern = r'<keybind\b[^>]*\bkey\s*=\s*["\']' + re.escape(key) + r'["\']'
    if re.search(pattern, content, re.IGNORECASE):
        raise SystemExit(
            f"Abbruch: {key} ist in {path} bereits belegt. "
            "Bitte den Konflikt zuerst manuell prüfen."
        )

block = [begin]
for key, action, attribute in bindings:
    block.extend([
        f'  <keybind key="{key}">',
        f'    <action name="{action}" {attribute} />',
        '  </keybind>',
    ])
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
print(f"labwc-Tastenkombinationen eingetragen: {path}")
PY

if [[ -n "${LABWC_PID:-}" ]] && kill -0 "$LABWC_PID" 2>/dev/null; then
    kill -HUP "$LABWC_PID"
elif command -v labwc >/dev/null 2>&1; then
    labwc --reconfigure
elif [[ -x "$HOME/.local/bin/labwc" ]]; then
    "$HOME/.local/bin/labwc" --reconfigure
else
    echo "FEHLER: labwc zum Neuladen der Konfiguration nicht gefunden." >&2
    exit 1
fi

sleep 0.5
echo "labwc-Konfiguration neu geladen."
echo
echo "Verwendete Tastenkombinationen:"
echo "  Super+Shift+F12: virtuellen Monitor erstellen"
echo "  Super+Shift+F11: virtuellen Monitor fokussieren"
echo "  Super+Shift+F9:  physischen Monitor HDMI-A-1 fokussieren"
echo "  Super+Shift+F10: virtuellen Monitor entfernen"
