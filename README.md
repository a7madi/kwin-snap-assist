# Snap Assist for KDE Plasma

A KWin script that brings Windows-style **Snap Assist** to KDE Plasma 6.

Snap a window to the left or right side of the screen, and the rest of that
screen fills with live thumbnails of your other windows. Pick one and it snaps
into the remaining space.

## Features

- Shows up after any left/right snap: dragging to the screen edge or Meta+←/→.
- Works with any split ratio. If you have dragged Plasma's split line (for
  example 35% / 65%), the suggestions fill exactly the free part.
- Suggests windows from **all screens**. A window picked from another monitor
  is moved over and snapped.
- Snaps with Plasma's own quick tiling, so both windows stay linked when you
  drag the split line afterwards.
- Mouse or keyboard:

  | Key | Action |
  |---|---|
  | ← → | Previous / next window (wraps around) |
  | ↑ ↓ | Previous / next row |
  | Enter | Snap the selected window |
  | Esc | Dismiss |

- Dismiss it by clicking empty space, clicking or switching to any other
  window, or pressing Esc.

## Requirements

- KDE Plasma 6. Tested on Plasma 6.8.3, Wayland, two monitors.
- X11 has not been tested.

## Install

```bash
git clone https://github.com/a7madi/kwin-snap-assist.git
cd kwin-snap-assist
./reload.sh
```

`reload.sh` installs the script (or updates it), enables it and reloads it in
KWin. You don't need to log out.

To install by hand instead:

```bash
kpackagetool6 -t KWin/Script -i .
```

Then enable it in **System Settings → Window Management → KWin Scripts →
Snap Assist**.

## Uninstall

```bash
kpackagetool6 -t KWin/Script -r snap-assist
```

Or use the delete button next to it in the KWin Scripts settings page.

## How the keyboard works

KWin 6 never gives keyboard focus to windows created by scripts:
`InternalWindow::acceptsFocus()` is hard-coded to `false`, and KWin routes
only pointer and touch input to them. So the keys are KWin global shortcuts
that exist **only while the suggestions are visible**:

- They are registered when the suggestions appear and dropped as soon as they
  close. After that the keys reach your apps normally.
- KDE remembers their names. After the first use you will see six inactive
  entries named `Snap Assist: …` under **System Settings → Shortcuts → KWin**.
  They do nothing while the suggestions are hidden.

If arrows, Enter or Esc ever stop working in other apps, this removes the
entries:

```bash
for n in Left Right Up Down Return Escape; do
  qdbus-qt6 org.kde.kglobalaccel /kglobalaccel org.kde.KGlobalAccel.unregister kwin "Snap Assist: $n"
done
sed -i '/^Snap Assist/d' ~/.config/kglobalshortcutsrc
```

## Debug log

Logging is off by default. To see why the script did or did not show
suggestions:

```bash
kwriteconfig6 --file kwinrc --group Script-snap-assist --key Debug true
./reload.sh
journalctl --user -f | grep snap-assist
```

## Notes for hacking on it

- `contents/ui/Assistant.qml` holds all the logic and UI.
- `contents/ui/main.qml` only loads `Assistant.qml` with a changing query
  string. KWin caches QML components by URL for its whole lifetime, so without
  this, edits would not load until you log out.
- `Workspace.slotWindowQuickTileLeft/Right()` behaves like Meta+←/→: on a
  window that is already tiled to that side, it jumps to the next screen. The
  script untiles the chosen window first, then checks where it ended up.

## License

GPL-3.0. See [LICENSE](LICENSE).
