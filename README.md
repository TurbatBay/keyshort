# KeyShort

KeyShort is a tiny floating macOS keypad for broken or awkward keys. It shows only:

- `Esc`
- `1`
- `2`
- `3`
- `!`
- `@`
- `#`

The panel stays above other windows, can be dragged by the small handle on the left, and remembers where you leave it.

## Controls

- Click `Esc`, `1`, `2`, `3`, `!`, `@`, or `#` to send that key to the app you were using.
- Drag the dotted handle to move the panel.
- Drag the small bottom-right grip to resize it.
- Right-click or Control-click the panel for options.

## Floating Modes

The right-click menu includes:

- `Collapse` / `Expand` - shrink the keypad into a tiny `123` pill.
- `Dock to Edge` - keep the panel snapped to the nearest visible screen edge.
- `Snap to Nearest Edge` - immediately dock it to the closest edge.
- `Reset Size` - restore the default panel size.

## Build

```sh
./build.sh
```

The app is created at:

```text
build/KeyShort.app
```

## Run

Open `build/KeyShort.app`.

The first time you use it, macOS may ask for Accessibility permission. Allow `KeyShort` in:

```text
System Settings > Privacy & Security > Accessibility
```

If the buttons do not type into other apps after granting permission, quit and reopen KeyShort.

## Quit

Right-click or Control-click the floating panel, then choose `Quit KeyShort`.

## If It Does Not Type

1. Quit KeyShort from the right-click menu.
2. Open `build/KeyShort.app` again.
3. Right-click the panel and choose `Check Permission`.
4. If macOS says permission is missing, open Accessibility settings and toggle KeyShort off and back on.

After rebuilding the app, macOS can sometimes keep showing the old permission entry even though the app binary changed. Toggling the permission or removing and adding KeyShort again usually fixes that.

This project signs local builds with a stable `local.keyshort.KeyShort` designated requirement. Plain ad-hoc signing changes the app's code identity every time it is rebuilt, which can make Accessibility keep asking even when the old `KeyShort` row is enabled.
