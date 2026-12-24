#!/usr/bin/env bash
set -Eeuo pipefail

# Build a small labwc 0.20.2 patch that prevents native touch input from
# warping the compositor's global pointer cursor. It leaves touch delivery
# and labwc's mouse-emulation fallback unchanged.

readonly LABWC_REPO="https://github.com/labwc/labwc.git"
readonly LABWC_TAG="0.20.2"
readonly SOURCE_DIR="${LABWC_SRC_DIR:-$HOME/src/labwc-touchfix}"
readonly BUILD_DIR="$SOURCE_DIR/build"
readonly INSTALL_PREFIX="$HOME/.local"
readonly SESSION_FILE="/usr/share/wayland-sessions/labwc-touchfix.desktop"
JOBS="${LABWC_JOBS:-2}"
REGISTER_SESSION=0

die() {
    printf 'Fehler: %s\n' "$*" >&2
    exit 1
}

usage() {
    cat <<'EOF'
Verwendung:
  ./scripts/build-labwc-touchfix.sh
  ./scripts/build-labwc-touchfix.sh --register-session

Baut labwc 0.20.2 mit dem Touch-Cursor-Fix und installiert es nach ~/.local.
Mit --register-session wird zusätzlich ein eigener LightDM-Sitzungseintrag
unter /usr/share/wayland-sessions angelegt (sudo wird dafür benötigt).

Optionale Umgebungsvariablen:
  LABWC_SRC_DIR   Quellcode-Verzeichnis (Standard: ~/src/labwc-touchfix)
  LABWC_JOBS      parallele Build-Jobs (Standard: 2)
EOF
}

case "${1:-}" in
    "")
        ;;
    --register-session)
        REGISTER_SESSION=1
        ;;
    --help|-h)
        usage
        exit 0
        ;;
    *)
        usage >&2
        die "Unbekannte Option: $1"
        ;;
esac

for tool in git meson ninja pkg-config python3; do
    command -v "$tool" >/dev/null 2>&1 || die "'$tool' ist nicht installiert."
done

[[ "$JOBS" =~ ^[1-9][0-9]*$ ]] || die "LABWC_JOBS muss eine positive ganze Zahl sein."

mkdir -p "$(dirname "$SOURCE_DIR")"

if [[ ! -e "$SOURCE_DIR" ]]; then
    printf 'Lade labwc %s herunter ...\n' "$LABWC_TAG"
    git clone --depth 1 --branch "$LABWC_TAG" "$LABWC_REPO" "$SOURCE_DIR"
fi

[[ -d "$SOURCE_DIR/.git" ]] || die "$SOURCE_DIR existiert, ist aber kein Git-Repository."
[[ "$(git -C "$SOURCE_DIR" remote get-url origin)" == "$LABWC_REPO" ]] \
    || die "Unerwartetes Git-Remote in $SOURCE_DIR."

current_tag="$(git -C "$SOURCE_DIR" describe --tags --exact-match HEAD 2>/dev/null || true)"
[[ "$current_tag" == "$LABWC_TAG" ]] \
    || die "Der Quellcode steht nicht exakt auf Tag $LABWC_TAG (gefunden: ${current_tag:-unbekannt})."

if ! git -C "$SOURCE_DIR" diff --cached --quiet; then
    die "Es gibt vorgemerkte Git-Änderungen in $SOURCE_DIR. Bitte zuerst prüfen."
fi

mapfile -t changed_files < <(git -C "$SOURCE_DIR" diff --name-only)
for changed_file in "${changed_files[@]}"; do
    [[ "$changed_file" == "src/input/touch.c" ]] \
        || die "Unerwartete lokale Änderung in $changed_file. Bitte zuerst prüfen."
done

TOUCH_FILE="$SOURCE_DIR/src/input/touch.c"

python3 - "$TOUCH_FILE" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text()

patterns = [
    """\t\t\t\tif (touch_point_count == 1) {
\t\t\t\t\twlr_cursor_warp_absolute(seat->cursor, &event->touch->base,
\t\t\t\t\t\tevent->x, event->y);
\t\t\t\t}
""",
    """\t\tif (touch_point_count == 1) {
\t\t\twlr_cursor_warp_absolute(seat->cursor, &event->touch->base,
\t\t\t\tevent->x, event->y);
\t\t}
""",
]

counts = [source.count(pattern) for pattern in patterns]

if counts == [1, 1]:
    for pattern in patterns:
        source = source.replace(pattern, "", 1)
    path.write_text(source)
    print("Touch-Fix angewendet: native Touch-Eingaben verschieben den Cursor nicht mehr.")
elif counts == [0, 0]:
    print("Touch-Fix ist bereits vorhanden.")
else:
    raise SystemExit(
        "Abbruch: Der Quellcode passt nicht zum erwarteten labwc-0.20.2-Stand "
        f"(Trefferzahlen: {counts}). Es wurde nichts geändert."
    )

if "wlr_cursor_warp_absolute(seat->cursor" in source:
    raise SystemExit("Abbruch: Unerwarteter Cursor-Warp-Aufruf in touch.c gefunden.")
PY

git -C "$SOURCE_DIR" diff --check

MESON_OPTIONS=(
    "--prefix=$INSTALL_PREFIX"
    --buildtype=release
    -Dman-pages=disabled
    -Dsystemd-session=disabled
    -Dtest=disabled
)

if [[ -f "$BUILD_DIR/build.ninja" ]]; then
    # Reuse an existing build (for example one configured manually before
    # this script was added). Use meson configure to update options safely.
    meson configure "$BUILD_DIR" "${MESON_OPTIONS[@]}"
elif [[ -d "$BUILD_DIR" ]] && [[ -n "$(find "$BUILD_DIR" -mindepth 1 -maxdepth 1 -print -quit)" ]]; then
    die "Das Build-Verzeichnis existiert, enthält aber kein build.ninja: $BUILD_DIR. Bitte erst manuell prüfen."
else
    # Pass the source directory explicitly; the script may be run from the
    # Waydroid-Web repository rather than from the labwc source directory.
    meson setup "$BUILD_DIR" "$SOURCE_DIR" "${MESON_OPTIONS[@]}"
fi

meson compile -C "$BUILD_DIR" -j "$JOBS"
meson install -C "$BUILD_DIR"

[[ -x "$INSTALL_PREFIX/bin/labwc" ]] || die "Die Installation von labwc ist fehlgeschlagen."

printf '\nInstallierte Version:\n'
"$INSTALL_PREFIX/bin/labwc" --version

if (( REGISTER_SESSION )); then
    command -v sudo >/dev/null 2>&1 || die "'sudo' wird zum Registrieren der LightDM-Sitzung benötigt."

    session_tmp="$(mktemp)"
    trap 'rm -f "$session_tmp"' EXIT

    cat > "$session_tmp" <<EOF
[Desktop Entry]
Name=labwc (Touch Fix)
Comment=labwc 0.20.2 without native-touch cursor warping
Exec="$INSTALL_PREFIX/bin/labwc"
TryExec=$INSTALL_PREFIX/bin/labwc
Icon=labwc
Type=Application
DesktopNames=labwc;wlroots
EOF

    sudo install -D -m 0644 "$session_tmp" "$SESSION_FILE"
    printf '\nLightDM-Sitzung registriert: %s\n' "$SESSION_FILE"
    printf 'Beim nächsten Anmelden kann „labwc (Touch Fix)“ ausgewählt werden.\n'
fi
