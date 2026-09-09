# Wayland Prompter

A **Wayland-native overlay teleprompter** that stays on top of everything — including fullscreen LibreOffice — using `wlr-layer-shell` (`LayerOverlay`). Built for KDE Plasma KWin Wayland with `PyQt6 + QML + LayerShellQt`.

## Features

- **True Wayland always-on-top** via `org.kde.layershell` (`LayerShell.Window.LayerOverlay`) — survives fullscreen apps (LibreOffice Impress, browsers, MPV). Falls back to `WindowStaysOnTopHint` on non-layer-shell compositors.
- **Top strip centered** — resizable via drag handles (sides + bottom), movable vertically via header drag or slider (`topMargin`).
- **Speed cues** — place `{speed:2.5}` or `{speed:0.6x}` at the start of a paragraph. The cue sets the speed until the next tag. Range 0.05–10x, multiplied by base speed (45 px/s) and the user slider (0.2–3.0x).
- **Controls** — Play/Pause, Reset, Open file, Font size (14–72), Opacity (0.25–1.0), Mirror toggles, speed multiplier, top position.
- **Transparency** — rounded dark background with adjustable opacity.
- **Reading line** — yellow indicator at middle when playing.

## Requirements

- KDE Plasma 6 / KWin Wayland (tested 6.7.4) or any wlroots/KWin compositor supporting `wlr-layer-shell`
- `layer-shell-qt` + QML plugin `/usr/lib/qt6/qml/org/kde/layershell/` (already on CachyOS)
- Python 3.10+ and `PyQt6`

```
pip install -r requirements.txt
# or sudo pacman -S python-pyqt6 layer-shell-qt qt6-declarative
```

## Usage

```bash
python3 main.py
# or
./main.py
# open a prompt immediately
./run.sh slayt_prova.txt
```

1. Window appears as a centered top strip.
2. **Open** → pick `.txt` / `.md` / `.srt` file (see `sample.txt`) or edit `rawText` directly.
3. **Play** (Space) — text scrolls bottom→top. Speed varies per `{speed:X}` segment based on what’s at the reading line.
4. Click viewport to pause/play, double-click to reset.
5. Drag header to move vertically, edges to resize.

### Speed tag syntax

```
{speed:1} Normal paragraph

{speed:2} Fast paragraph

{speed:0.5} Slow paragraph
```

- Tags are removed from display and only affect speed. Put tags between paragraphs because each speed cue starts a new text block.
- Untagged prefix defaults to `1.0`.
- Example: `sample.txt` has full demo.

### Shortcuts

- `Space` — Play/Pause
- `R` — Reset to top
- `+/-` — Speed multiplier
- `Esc` — Toggle controls
- `F11` — Fullscreen

## Architecture

- `main.py` — `QGuiApplication` + `QQmlApplicationEngine`, exposes `FileHelper` for file I/O, loads `qml/Main.qml`.
- `qml/Main.qml` — Single `Window` with attached `LayerShell.Window` properties (`LayerOverlay`, `AnchorTop`, `margins`, `exclusionZone:0`). Contains `Flickable` + `Repeater` of `Text` delegates per segment, `Timer` (16ms) for variable-speed scroll.
- Speed lookup: precomputed `segmentOffsets` (startY/endY per segment) → `speedAtY(centerY)`.

## Wayland Notes

- **Why layer-shell?** X11 `StayOnTop` is ignored on Wayland. Only `wlr-layer-shell` gives compositor-guaranteed layering. `LayerOverlay` > `LayerTop` for fullscreen coverage.
- **Keyboard** — `KeyboardInteractivityOnDemand`, so shortcuts work after the overlay receives focus without reserving the keyboard globally.
- **Margins** — used to offset from top; set via `({left:0, top: topMargin, right:0, bottom:0})` binding (avoids `Qt.margins()` not-in-binding warning in Qt 6 QML 2.15 compat).
- **GNOME / Sway** — same QML works if compositor supports layer-shell; otherwise window falls back to normal top-hint.

## Troubleshooting

- `WARN: Property 'margins' of object Qt(...) is not a function` — fixed by using object literal for margins.
- No overlay on X11 — set `QT_QPA_PLATFORM=wayland` or run inside Wayland session (`$XDG_SESSION_TYPE` == `wayland`).
- File not loading via XHR — fallback uses Python `FileHelper.loadFile()`.

## Files

- `main.py` — entry point
- `qml/Main.qml` — QML interface
- `sample.txt` — demo with speed tags
- `prompter.desktop` — desktop entry
