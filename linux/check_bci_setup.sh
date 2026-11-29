#!/usr/bin/env bash
# Checks the BCI Workshop 2026 setup on Ubuntu. Read-only except for a temp sketch folder.
# Mirrors the checks the Hub's diagnostics page runs on Windows and macOS.
#
# Usage: bash check_bci_setup.sh [--no-hardware]
#   --no-hardware  skip the microphone and serial-permission checks (for CI or VMs)
NO_HW=0
[ "${1:-}" = "--no-hardware" ] && NO_HW=1
export PATH="$HOME/.local/bin:$PATH"
ROOT="${BCI_ROOT:-$HOME/BCI_Workshop_2026}"
PY="$ROOT/.venv/bin/python"
TOOLS="$ROOT/tools"
pass=0; fail=0
ok()  { echo "  OK    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }

echo "== System"
echo "  $(. /etc/os-release; echo "$PRETTY_NAME") on $(uname -m)"
[ "$(uname -m)" = "x86_64" ] && ok "64-bit Intel/AMD CPU" || bad "Not x86_64: OpenBCI GUI, LabRecorder and Arduino IDE builds are x86_64 only"
if [ "$NO_HW" = 0 ]; then
  id -nG | grep -qw dialout && ok "You are in the dialout group (serial ports)" || bad "Not in dialout group yet (run step 2, then log out and back in)"
fi
dpkg-query -W -f='${Status}' brltty 2>/dev/null | grep -q "ok installed" && bad "brltty is installed and may grab CH340 Arduino boards (see step 2)" || ok "brltty not installed"

echo "== Python environment"
if [ -x "$PY" ]; then
  ok "Workshop venv: $("$PY" --version)"
  BCI_NO_HW="$NO_HW" "$PY" - <<'PYEOF' && ok "Python checks passed" || bad "Python checks failed (see messages above)"
import os, sys, time
errors = 0
def step(name, fn):
    global errors
    try:
        msg = fn()
        print(f"    ok   {name}: {msg}")
    except Exception as e:
        errors += 1
        print(f"    FAIL {name}: {type(e).__name__}: {e}")

def imports():
    import serial, numpy, scipy, PyQt6, sounddevice, matplotlib, mne, pylsl, brainflow, jupyterlab, ipywidgets, pyqtgraph, pyxdf
    return f"Python {sys.version.split()[0]}, all packages import"

def gui():
    import tkinter
    r = tkinter.Tk(); r.withdraw(); r.update(); r.destroy()
    from PyQt6.QtWidgets import QApplication
    QApplication.instance() or QApplication([])
    return "tkinter + PyQt6 windows can open"

def lsl():
    import pylsl
    info = pylsl.StreamInfo("UbuntuCheck", "EEG", 1, 100, "float32", "ubuntu_check_01")
    out = pylsl.StreamOutlet(info)
    streams = pylsl.resolve_byprop("name", "UbuntuCheck", timeout=5.0)
    assert streams, "could not find the local test stream"
    inlet = pylsl.StreamInlet(streams[0]); inlet.open_stream(timeout=3.0)
    got = []
    for i in range(10):
        out.push_sample([float(i)]); time.sleep(0.01)
    for _ in range(10):
        s, _ = inlet.pull_sample(timeout=1.0)
        if s is not None: got.append(s[0])
    assert got, "no samples received"
    return f"LSL loopback works ({len(got)} samples, liblsl {pylsl.library_version()})"

def brainflow():
    from brainflow.board_shim import BoardShim, BrainFlowInputParams, BoardIds
    BoardShim.disable_board_logger()
    b = BoardShim(BoardIds.SYNTHETIC_BOARD.value, BrainFlowInputParams())
    b.prepare_session(); b.start_stream(); time.sleep(0.5)
    d = b.get_board_data(); b.stop_stream(); b.release_session()
    assert d.shape[1] > 0, "no samples"
    return f"BrainFlow synthetic board streams ({d.shape[1]} samples)"

def mic():
    import sounddevice as sd
    ins = [d["name"] for d in sd.query_devices() if d["max_input_channels"] > 0]
    assert ins, "no microphone input device found"
    with sd.InputStream(channels=1, samplerate=16000, blocksize=512):
        pass
    return f"microphone opens ({ins[0]})"

checks = [("imports", imports), ("gui", gui), ("lsl", lsl), ("brainflow", brainflow)]
if os.environ.get("BCI_NO_HW") != "1":
    checks.append(("mic", mic))
for n, f in checks:
    step(n, f)
sys.exit(1 if errors else 0)
PYEOF
else
  bad "No venv at $ROOT/.venv (step 3)"
fi

echo "== Arduino"
if command -v arduino-cli >/dev/null; then
  ok "arduino-cli $(arduino-cli version | awk '{print $3}')"
  arduino-cli core list | grep -q "arduino:avr" && ok "arduino:avr core installed" || bad "arduino:avr core missing"
  for lib in Servo AccelStepper "Adafruit ADS1X15" "Adafruit NeoPixel"; do
    arduino-cli lib list | grep -q "^$lib " && ok "library $lib" || bad "library $lib missing"
  done
  T=$(mktemp -d); mkdir -p "$T/smoke"
  printf '#include <Servo.h>\n#include <AccelStepper.h>\nServo s;\nvoid setup(){ s.attach(3); }\nvoid loop(){}\n' > "$T/smoke/smoke.ino"
  arduino-cli compile --fqbn arduino:avr:uno "$T/smoke" >/dev/null 2>&1 && ok "Test sketch compiles for Arduino Uno" || bad "Test sketch failed to compile"
  rm -rf "$T"
else
  bad "arduino-cli not found (step 4)"
fi
ls "$TOOLS"/arduino-ide_*_Linux_64bit.AppImage >/dev/null 2>&1 && ok "Arduino IDE AppImage present" || bad "Arduino IDE AppImage missing in $TOOLS"

echo "== Apps"
find "$TOOLS/openbci_gui" -name OpenBCI_GUI -type f 2>/dev/null | grep -q . && ok "OpenBCI GUI present" || bad "OpenBCI GUI missing (step 5)"
if command -v LabRecorder >/dev/null; then
  if ldd "$(command -v LabRecorder)" 2>&1 | grep -q "not found"; then
    bad "LabRecorder is installed but cannot start (missing libraries). Re-run step 6"
  else
    ok "LabRecorder installed and its libraries load"
  fi
else
  bad "LabRecorder command not found (step 6)"
fi
[ -f "$TOOLS/serial_port_lsl.py" ] && ok "SerialPortLSL helper present" || bad "serial_port_lsl.py missing (step 7)"
[ -d "$ROOT/Materials/.git" ] && ok "Course materials cloned" || bad "Course materials not cloned (step 8)"

echo
echo "Passed: $pass   Failed: $fail"
[ "$fail" -eq 0 ]
