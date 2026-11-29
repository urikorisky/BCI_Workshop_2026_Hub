# BCI Workshop 2026 on Ubuntu

The Workshop Hub app is built for Windows and macOS only. On Ubuntu, this folder gives you the same setup with one script: the same tools, at the same versions the Hub installs (see [`manifest.json`](../manifest.json)), in the same `~/BCI_Workshop_2026` folder the Hub uses on macOS.

Supported: Ubuntu 22.04, 24.04 and newer, on a 64-bit Intel/AMD (`x86_64`) laptop. OpenBCI GUI, LabRecorder and the Arduino IDE have no ARM Linux builds, so if `uname -m` prints `aarch64`, tell the course staff.

Plan on 20 to 40 minutes and about 1.5 GB of downloads.

---

## Install

```bash
curl -LO https://raw.githubusercontent.com/urikorisky/BCI_Workshop_2026_Hub/main/linux/install_ubuntu.sh
bash install_ubuntu.sh
```

It asks for your password for the steps that need `sudo` (system packages, serial port access, LabRecorder). When it finishes, **log out and back in** so you can use the USB serial ports.

The script finishes by running [`check_bci_setup.sh`](check_bci_setup.sh). Every line should say `OK` and it ends with `Failed: 0`. If a step fails (for example a download times out), just run `bash install_ubuntu.sh` again: finished steps are skipped.

Options:

| Option | What it does |
|---|---|
| `--remove-brltty` | Remove `brltty` without asking (see [Troubleshooting](#troubleshooting)). |
| `--keep-brltty` | Keep `brltty` without asking. |
| `--only python,arduino` | Run only some steps: `system`, `serial`, `python`, `arduino`, `openbci`, `labrecorder`, `serial_lsl`, `materials`, `shortcuts`, `check`. |

### What gets installed

| Hub component | On Ubuntu |
|---|---|
| Python 3.11 environment (`uv`) | `~/BCI_Workshop_2026/.venv`, with the Hub's package list, the `setuptools<81` pin BrainFlow needs, and `pyqtgraph` and `pyxdf`, which the course scripts import. Uses uv's own Python, so a conda or system Python doesn't interfere. |
| Arduino IDE 2.3.4, `arduino-cli` 1.1.1, `arduino:avr`, Servo, AccelStepper, Adafruit ADS1X15, Adafruit NeoPixel | IDE AppImage in `~/BCI_Workshop_2026/tools`, `arduino-cli` in `~/.local/bin`. Both share the same libraries. |
| CH340 and FTDI drivers | Built into Ubuntu. The script adds you to the `dialout` group instead. |
| OpenBCI GUI 6.0.0-beta.1 | Official Linux build in `~/BCI_Workshop_2026/tools/openbci_gui`. |
| LabRecorder 1.18.1 | Official `.deb`. On Ubuntu 22.04 and 24.04, whose Qt is older than the 6.8 that 1.18.x needs, the script installs LabRecorder 1.16.4 instead (same `.xdf` files). |
| SerialPortLSL | Windows only, so the script uses the Hub's Python version ([`serial_port_lsl.py`](../src-tauri/resources/serial_port_lsl.py)), the same one the Hub installs on macOS. |
| Course materials | Cloned into `~/BCI_Workshop_2026/Materials`. |
| Thonny, GitHub Desktop, Antigravity (optional) | Not installed. See [Optional tools](#optional-tools). |

System packages it adds with `apt`: `git curl unzip libportaudio2` (for `sounddevice`), `libegl1 libgl1 libxkbcommon-x11-0 libxcb-cursor0` (for PyQt6 windows) and `libfuse2t64` or `libfuse2` (for the Arduino IDE AppImage).

---

## Daily use

Print or keep open the one-page **[cheat sheet (PDF)](cheat_sheet.pdf)**. It has every command below plus connecting hardware, Arduino from the terminal and recording a session.

The script adds these commands, and the apps also appear in the Ubuntu app menu with "(BCI Workshop)" in their names. Open a new terminal after installing so the commands are found.

| To | Run |
|---|---|
| Switch to the workshop Python and folder (also turns off conda's `base`) | `bci` |
| Get the day's new course files | `bci-update` |
| Check the whole setup | `bci-check` |
| List plugged-in serial devices | `ports` |
| Start the Arduino IDE | `arduino-ide &` |
| Start the OpenBCI GUI | `openbci &` |
| Start LabRecorder | `LabRecorder &` |
| Start SerialPortLSL (Arduino serial to LSL) | `serial-lsl &` |
| Start JupyterLab in the course materials | `bci-jupyter` |
| Run a course script | `bci`, then `python Materials/Scripts/<folder>/<file>.py` |

`bci` is a shell function the script adds to `~/.bashrc` (between `# >>> BCI Workshop 2026 >>>` markers). The others are small scripts in `~/.local/bin`. In an editor (VS Code, Thonny, Antigravity), choose `~/BCI_Workshop_2026/.venv/bin/python` as the interpreter.

### Connecting hardware

- Plug the board in, then run `ls /dev/ttyUSB* /dev/ttyACM*`. A CH340 Arduino clone and the OpenBCI dongle show up as `/dev/ttyUSB0`, a genuine Arduino Uno as `/dev/ttyACM0`.
- Arduino IDE: *Tools → Board → Arduino Uno*, and *Tools → Port →* that device.
- OpenBCI GUI: *Cyton → Serial (from Dongle)*, then the `/dev/ttyUSB…` port. Choose *Synthetic* to try it without hardware.
- Only one program can use a port at a time. Close the Arduino Serial Monitor before starting SerialPortLSL or a Python script on the same port.

---

## Troubleshooting

| Problem | Fix |
|---|---|
| `Permission denied` on `/dev/ttyUSB0` | Run `groups`. If `dialout` is missing, log out and back in (or reboot). |
| The Arduino port appears, then vanishes a second later | `brltty` (a braille display service) grabbed it. Unless you use a braille display: `sudo apt remove brltty`. |
| Arduino IDE closes right away | Start it with `arduino-ide` (it adds `--no-sandbox`, which Ubuntu 24.04+ needs for AppImages). If it says FUSE is missing: `sudo apt install libfuse2t64` (or `libfuse2` on 22.04). |
| `LabRecorder: ... version 'Qt_6.8' not found` | Run `bash install_ubuntu.sh --only labrecorder` to switch to the version that matches your Ubuntu. |
| `dpkg returned an error code (1)` installing `liblsl` | Don't install the separate `liblsl` package next to LabRecorder 1.18.x: it already includes it. Run `sudo dpkg --configure -a`, then `bash install_ubuntu.sh --only labrecorder`. |
| `pkg_resources is deprecated` warning, or a red `ERR` line from LSL in the check | Expected and harmless. |

The Hub's Google sign-in and check-in don't run on Ubuntu. Send the output of `check_bci_setup.sh` to the course staff instead, so they know your setup is ready.

## Optional tools

| Tool | On Ubuntu |
|---|---|
| Thonny | `sudo apt install thonny`, then *Tools → Options → Interpreter* → `~/BCI_Workshop_2026/.venv/bin/python`. |
| Antigravity | Download the Linux build from [antigravity.google/download](https://antigravity.google/download). |
| GitHub Desktop | No official Linux version. Plain `git` (installed by the script) does the same job. |

## Updating the cheat sheet

`cheat_sheet.pdf` is rendered from [`cheat_sheet.html`](cheat_sheet.html). After editing the HTML, print it to PDF from Chromium (A4, background graphics on, one page), or with Playwright:

```bash
node -e "const {chromium}=require('playwright');(async()=>{const b=await chromium.launch();const p=await b.newPage();await p.goto('file://'+process.cwd()+'/linux/cheat_sheet.html');await p.pdf({path:'linux/cheat_sheet.pdf',preferCSSPageSize:true,printBackground:true});await b.close()})()"
```
