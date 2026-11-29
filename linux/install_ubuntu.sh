#!/usr/bin/env bash
# BCI Workshop 2026: Ubuntu setup
#
# Installs the same tools, at the same versions, that the Workshop Hub installs
# on Windows and macOS (see manifest.json). Everything goes into
# ~/BCI_Workshop_2026, the folder layout the Hub uses on macOS.
#
# Usage:
#   bash install_ubuntu.sh                 # install everything
#   bash install_ubuntu.sh --remove-brltty # remove brltty without asking
#   bash install_ubuntu.sh --keep-brltty   # keep brltty without asking
#   bash install_ubuntu.sh --only python   # run selected steps (comma separated)
#   bash install_ubuntu.sh --help
#
# Safe to run again: finished steps are skipped or refreshed.
# Steps that need sudo: system, serial, labrecorder.

set -euo pipefail

# ---- Versions: keep in sync with manifest.json ------------------------------
PYTHON_VERSION="3.11"
PYTHON_PACKAGES=(
  "setuptools>=68,<81"   # brainflow fails to import with setuptools 81+
  pyserial numpy scipy PyQt6 sounddevice matplotlib pylsl mne brainflow
  jupyterlab ipywidgets
)
# Not in manifest.json, but the course scripts import them (signal_analyzer,
# biofeedback_studio, xdf_visualizer in the StudentResources repo).
COURSE_EXTRA_PACKAGES=(pyqtgraph pyxdf)
ARDUINO_IDE_VERSION="2.3.4"
ARDUINO_CLI_VERSION="1.1.1"
ARDUINO_CORES=(arduino:avr)
ARDUINO_LIBRARIES=(Servo AccelStepper "Adafruit ADS1X15" "Adafruit NeoPixel")
OPENBCI_GUI_VERSION="6.0.0-beta.1"
LABRECORDER_VERSION="1.18.1"
LABRECORDER_LEGACY_VERSION="1.16.4"   # for Ubuntu 22.04/24.04 (Qt older than 6.8)
LIBLSL_LEGACY_VERSION="1.16.2"        # what LabRecorder 1.16.4 depends on
MATERIALS_REPO="https://github.com/urikorisky/BIU_BCI_Workshop_2026_StudentResources"
HUB_RAW="https://raw.githubusercontent.com/urikorisky/BCI_Workshop_2026_Hub/main"
# -----------------------------------------------------------------------------

ROOT="${BCI_ROOT:-$HOME/BCI_Workshop_2026}"
TOOLS="$ROOT/tools"
VENV="$ROOT/.venv"
BIN="$HOME/.local/bin"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

ALL_STEPS="system,serial,python,arduino,openbci,labrecorder,serial_lsl,materials,shortcuts,check"
STEPS="$ALL_STEPS"
REMOVE_BRLTTY="ask"

usage() {
  sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'
  echo "Steps: ${ALL_STEPS//,/, }"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --only) STEPS="$2"; shift 2 ;;
    --remove-brltty) REMOVE_BRLTTY="yes"; shift ;;
    --keep-brltty) REMOVE_BRLTTY="no"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 2 ;;
  esac
done

want() { [[ ",$STEPS," == *",$1,"* ]]; }
say()  { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
note() { printf '    %s\n' "$*"; }
warn() { printf '\033[1;33m    ! %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

# Download the first URL that works into $1.
fetch() {
  local out="$1"; shift
  local url
  for url in "$@"; do
    if curl -fL --retry 3 --progress-bar -o "$out.part" "$url"; then
      mv "$out.part" "$out"; return 0
    fi
    warn "Download failed: $url"
  done
  rm -f "$out.part"
  return 1
}

SUDO=""
if [ "$(id -u)" -ne 0 ]; then SUDO="sudo"; fi
if [ "$(id -u)" -eq 0 ] && [ -n "${SUDO_USER:-}" ]; then
  die "Run this without sudo:  bash install_ubuntu.sh  (it asks for your password when needed)."
fi

# ---- Preflight ---------------------------------------------------------------
[ -r /etc/os-release ] || die "This script is for Ubuntu (no /etc/os-release found)."
. /etc/os-release
[ "$(uname -m)" = "x86_64" ] || die "OpenBCI GUI, LabRecorder and the Arduino IDE only have x86_64 Linux builds. This computer is $(uname -m). Please tell the course staff."
case "${VERSION_CODENAME:-}" in
  jammy) CODENAME=jammy ;;
  noble) CODENAME=noble ;;
  *) CODENAME=noble
     [ "${ID:-}" = ubuntu ] || warn "Not Ubuntu (${PRETTY_NAME:-unknown}). Continuing with the Ubuntu 24.04 packages." ;;
esac
say "Setting up the BCI Workshop on ${PRETTY_NAME:-Linux} into $ROOT"
mkdir -p "$TOOLS" "$BIN"
ORIG_PATH="$PATH"
export PATH="$BIN:$PATH"
USER="${USER:-$(id -un)}"

# ---- 1. System packages ------------------------------------------------------
if want system; then
  say "1/10 System packages (sudo)"
  $SUDO apt-get update -qq
  # git/curl/unzip: downloads. libportaudio2: sounddevice. libegl1, libgl1,
  # libxkbcommon-x11-0, libxcb-cursor0: PyQt6 windows. python3-tk is not needed:
  # uv's Python ships its own Tk.
  $SUDO apt-get install -y git curl unzip ca-certificates \
    libportaudio2 libegl1 libgl1 libxkbcommon-x11-0 libxcb-cursor0
  # FUSE for the Arduino IDE AppImage: libfuse2t64 on 24.04+, libfuse2 on 22.04.
  $SUDO apt-get install -y libfuse2t64 2>/dev/null || $SUDO apt-get install -y libfuse2
fi

# ---- 2. Serial port access (replaces the CH340/FTDI drivers) -----------------
if want serial; then
  say "2/10 USB serial access (sudo)"
  note "Ubuntu already has the CH340 and FTDI drivers. Adding you to the dialout group."
  if id -nG "$USER" | grep -qw dialout; then
    note "Already in dialout."
  else
    $SUDO usermod -aG dialout "$USER"
    NEED_RELOGIN=1
  fi
  if dpkg-query -W -f='${Status}' brltty 2>/dev/null | grep -q "ok installed"; then
    note "brltty (a braille display service) is installed. It often grabs CH340"
    note "Arduino boards so they disappear right after you plug them in."
    if [ "$REMOVE_BRLTTY" = ask ] && [ -t 0 ]; then
      read -r -p "    Remove brltty? Say n if you use a braille display. [Y/n] " ans
      case "$ans" in [nN]*) REMOVE_BRLTTY=no ;; *) REMOVE_BRLTTY=yes ;; esac
    fi
    if [ "$REMOVE_BRLTTY" = yes ]; then
      $SUDO apt-get remove -y brltty
    else
      warn "Keeping brltty. If the Arduino port vanishes, run: sudo apt remove brltty"
    fi
  fi
fi

# ---- 3. Python environment ---------------------------------------------------
if want python; then
  say "3/10 Workshop Python $PYTHON_VERSION environment"
  if ! command -v uv >/dev/null; then
    # Same uv release archive the Hub downloads (manifest.json: components.uv).
    note "Installing uv into ~/.local/bin (no sudo)"
    UVTGZ="$TOOLS/uv.tar.gz"
    fetch "$UVTGZ" "https://github.com/astral-sh/uv/releases/latest/download/uv-x86_64-unknown-linux-gnu.tar.gz" \
      || die "Could not download uv."
    tar -xzf "$UVTGZ" -C "$BIN" --strip-components=1 uv-x86_64-unknown-linux-gnu/uv uv-x86_64-unknown-linux-gnu/uvx
    rm -f "$UVTGZ"
  fi
  # only-managed: ignore conda or system Pythons, the same way the Hub does.
  uv python install "$PYTHON_VERSION"
  if [ ! -x "$VENV/bin/python" ]; then
    uv venv "$VENV" --python "$PYTHON_VERSION" --python-preference only-managed
  fi
  uv pip install --python "$VENV/bin/python" "${PYTHON_PACKAGES[@]}" "${COURSE_EXTRA_PACKAGES[@]}"
fi

# ---- 4. Arduino IDE, CLI, cores and libraries --------------------------------
if want arduino; then
  say "4/10 Arduino IDE $ARDUINO_IDE_VERSION and libraries"
  IDE="arduino-ide_${ARDUINO_IDE_VERSION}_Linux_64bit.AppImage"
  if [ ! -x "$TOOLS/$IDE" ]; then
    fetch "$TOOLS/$IDE" \
      "https://downloads.arduino.cc/arduino-ide/$IDE" \
      "https://github.com/arduino/arduino-ide/releases/download/$ARDUINO_IDE_VERSION/$IDE" \
      || die "Could not download the Arduino IDE."
    chmod +x "$TOOLS/$IDE"
  fi
  if ! "$BIN/arduino-cli" version 2>/dev/null | grep -q "$ARDUINO_CLI_VERSION"; then
    CLI="arduino-cli_${ARDUINO_CLI_VERSION}_Linux_64bit.tar.gz"
    fetch "$TOOLS/$CLI" \
      "https://downloads.arduino.cc/arduino-cli/$CLI" \
      "https://github.com/arduino/arduino-cli/releases/download/v$ARDUINO_CLI_VERSION/$CLI" \
      || die "Could not download arduino-cli."
    tar -xzf "$TOOLS/$CLI" -C "$BIN" arduino-cli
    rm -f "$TOOLS/$CLI"
  fi
  # arduino-cli and the IDE share ~/.arduino15 and ~/Arduino/libraries,
  # so the IDE sees everything installed here.
  arduino-cli core update-index
  arduino-cli core install "${ARDUINO_CORES[@]}"
  arduino-cli lib update-index
  arduino-cli lib install "${ARDUINO_LIBRARIES[@]}"
fi

# ---- 5. OpenBCI GUI ----------------------------------------------------------
if want openbci; then
  say "5/10 OpenBCI GUI $OPENBCI_GUI_VERSION"
  if find "$TOOLS/openbci_gui" -name OpenBCI_GUI -type f 2>/dev/null | grep -q .; then
    note "Already installed."
  else
    ZIP="openbcigui_v${OPENBCI_GUI_VERSION}_linux64.zip"
    fetch "$TOOLS/$ZIP" \
      "https://github.com/OpenBCI/OpenBCI_GUI/releases/download/v$OPENBCI_GUI_VERSION/$ZIP" \
      || die "Could not download the OpenBCI GUI."
    rm -rf "$TOOLS/openbci_gui"
    unzip -q "$TOOLS/$ZIP" -d "$TOOLS/openbci_gui"
    rm -f "$TOOLS/$ZIP"
  fi
  chmod +x "$(find "$TOOLS/openbci_gui" -name OpenBCI_GUI -type f | head -1)"
fi

# ---- 6. LabRecorder ----------------------------------------------------------
if want labrecorder; then
  # LabRecorder 1.18.x Linux builds need Qt 6.8 or newer, which Ubuntu only
  # ships from 25.04 on. On 22.04 and 24.04 the 1.18.1 .deb installs but cannot
  # start, so there we install 1.16.4, the last release built against the
  # Ubuntu Qt, plus the liblsl package it depends on. Recordings are the same
  # .xdf format.
  QT_VER="$(apt-cache show --no-all-versions libqt6core6t64 libqt6core6 2>/dev/null | awk '/^Version:/{print $2; exit}')"
  if [ -n "$QT_VER" ] && dpkg --compare-versions "$QT_VER" ge 6.8; then
    LR_VER="$LABRECORDER_VERSION"
    LR_DEBS=("https://github.com/labstreaminglayer/App-LabRecorder/releases/download/v$LR_VER/LabRecorder-${LR_VER}-${CODENAME}_x86_64.deb")
  else
    LR_VER="$LABRECORDER_LEGACY_VERSION"
    LR_DEBS=("https://github.com/sccn/liblsl/releases/download/v$LIBLSL_LEGACY_VERSION/liblsl-${LIBLSL_LEGACY_VERSION}-${CODENAME}_amd64.deb"
             "https://github.com/labstreaminglayer/App-LabRecorder/releases/download/v$LR_VER/LabRecorder-${LR_VER}-${CODENAME}_amd64.deb")
  fi
  say "6/10 LabRecorder $LR_VER (sudo)"
  # 1.18.x bundles its own liblsl. Never install the separate liblsl .deb next
  # to it: both own /usr/lib/liblsl.so and dpkg stops with an error.
  if command -v LabRecorder >/dev/null && ! ldd "$(command -v LabRecorder)" 2>&1 | grep -q "not found"; then
    note "Already installed and its libraries load."
  else
    if command -v LabRecorder >/dev/null; then
      warn "The installed LabRecorder cannot start on this Ubuntu (missing libraries). Replacing it."
      $SUDO apt-get remove -y labrecorder liblsl >/dev/null 2>&1 || true
    fi
    FILES=()
    for url in "${LR_DEBS[@]}"; do
      f="$TOOLS/$(basename "$url")"
      fetch "$f" "$url" || die "Could not download $(basename "$url")."
      FILES+=("$f")
    done
    $SUDO apt-get install -y "${FILES[@]}" || die "apt could not install LabRecorder. Run  sudo dpkg --configure -a  and try again."
    rm -f "${FILES[@]}"
  fi
fi

# ---- 7. SerialPortLSL --------------------------------------------------------
if want serial_lsl; then
  say "7/10 SerialPortLSL helper"
  note "The official SerialPortLSL app is Windows only. Using the Hub's Python version."
  LOCAL="$SCRIPT_DIR/../src-tauri/resources/serial_port_lsl.py"
  if [ -f "$LOCAL" ]; then
    cp "$LOCAL" "$TOOLS/serial_port_lsl.py"
  else
    fetch "$TOOLS/serial_port_lsl.py" "$HUB_RAW/src-tauri/resources/serial_port_lsl.py" \
      || die "Could not download serial_port_lsl.py."
  fi
fi

# ---- 8. Course materials -----------------------------------------------------
if want materials; then
  say "8/10 Course materials"
  if [ -d "$ROOT/Materials/.git" ]; then
    git -C "$ROOT/Materials" pull --ff-only || warn "Could not update Materials (local changes?)."
  else
    git clone "$MATERIALS_REPO" "$ROOT/Materials"
  fi
fi

# ---- 9. Terminal commands and app-menu entries -------------------------------
make_cmd() {  # make_cmd NAME COMMAND...
  local name="$1"; shift
  printf '#!/usr/bin/env bash\nexec %s "$@"\n' "$*" > "$BIN/$name"
  chmod +x "$BIN/$name"
}
make_menu() {  # make_menu FILE "Name" EXEC [terminal]
  local apps="$HOME/.local/share/applications"
  mkdir -p "$apps"
  cat > "$apps/$1.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=$2
Exec=$3
Terminal=${4:-false}
Categories=Education;Science;
EOF
}
if want shortcuts; then
  say "9/10 Terminal commands and app-menu entries"
  IDE="$TOOLS/arduino-ide_${ARDUINO_IDE_VERSION}_Linux_64bit.AppImage"
  GUI="$(find "$TOOLS/openbci_gui" -name OpenBCI_GUI -type f 2>/dev/null | head -1)"
  if [ -x "$IDE" ]; then
    # --no-sandbox: Ubuntu 24.04+ blocks the Electron sandbox inside AppImages.
    make_cmd arduino-ide "\"$IDE\" --no-sandbox"
    make_menu bci-arduino-ide "Arduino IDE (BCI Workshop)" "$BIN/arduino-ide"
  fi
  if [ -n "$GUI" ]; then
    make_cmd openbci "\"$GUI\""
    make_menu bci-openbci-gui "OpenBCI GUI (BCI Workshop)" "$BIN/openbci"
  fi
  if [ -f "$TOOLS/serial_port_lsl.py" ]; then
    make_cmd serial-lsl "\"$VENV/bin/python\" \"$TOOLS/serial_port_lsl.py\""
    make_menu bci-serial-lsl "SerialPortLSL (BCI Workshop)" "$BIN/serial-lsl"
  fi
  if [ -x "$VENV/bin/jupyter" ]; then
    make_cmd bci-jupyter "\"$VENV/bin/jupyter\" lab --notebook-dir \"$ROOT/Materials\""
    make_menu bci-jupyter "JupyterLab (BCI Workshop)" "$BIN/bci-jupyter" true
  fi
  make_cmd bci-update "git -C \"$ROOT/Materials\" pull --ff-only"
  make_cmd bci-check "bash \"$TOOLS/check_bci_setup.sh\""
  cat > "$BIN/ports" <<'EOF'
#!/usr/bin/env bash
# Lists USB serial devices: CH340 clones and the OpenBCI dongle are ttyUSB*, a genuine Uno is ttyACM*.
ls -l /dev/ttyUSB* /dev/ttyACM* 2>/dev/null || echo "No serial device plugged in"
EOF
  chmod +x "$BIN/ports"
  # `bci` has to change the current shell (activate the venv, cd), so it is a
  # shell function in ~/.bashrc rather than a command. The block is replaced
  # on every run, so re-running the installer doesn't duplicate it.
  RC="$HOME/.bashrc"
  touch "$RC"
  sed -i '/^# >>> BCI Workshop 2026 >>>$/,/^# <<< BCI Workshop 2026 <<<$/d' "$RC"
  cat >> "$RC" <<EOF
# >>> BCI Workshop 2026 >>>
# bci: switch to the workshop Python (turning off conda's base) and go to the workshop folder.
function bci { conda deactivate 2>/dev/null; source "$VENV/bin/activate" && cd "$ROOT"; }
case ":\$PATH:" in *":\$HOME/.local/bin:"*) ;; *) export PATH="\$HOME/.local/bin:\$PATH" ;; esac
# <<< BCI Workshop 2026 <<<
EOF
  note "Open a new terminal, then: bci, bci-update, bci-check, ports,"
  note "arduino-ide, openbci, LabRecorder, serial-lsl, bci-jupyter"
fi

# ---- 10. Check ----------------------------------------------------------------
if want check; then
  say "10/10 Checking the setup"
  LOCAL="$SCRIPT_DIR/check_bci_setup.sh"
  if [ -f "$LOCAL" ]; then
    cp "$LOCAL" "$TOOLS/check_bci_setup.sh"
  else
    fetch "$TOOLS/check_bci_setup.sh" "$HUB_RAW/linux/check_bci_setup.sh" || true
  fi
  if [ -f "$TOOLS/check_bci_setup.sh" ]; then
    bash "$TOOLS/check_bci_setup.sh" || warn "Some checks failed. See the FAIL lines above."
  fi
fi

say "Done."
if [ "${NEED_RELOGIN:-0}" = 1 ]; then
  warn "Log out and back in (or reboot) so the serial port permission takes effect."
fi
case ":$ORIG_PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) note "Open a new terminal so ~/.local/bin is on your PATH." ;;
esac
note "Commands are listed in linux/README.md and on linux/cheat_sheet.pdf."
