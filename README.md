# MagicPinch

A macOS menu-bar app that adds pinch-to-zoom to the Apple Magic Mouse.

Spread or pinch two fingers on the mouse surface and MagicPinch posts the same
magnify gesture a trackpad produces, so it works in any app that supports
pinch-to-zoom (Safari, Preview, Maps, Photos, ...).

## Build and run

Requires macOS 13+ and the Xcode command-line tools.

```bash
./build.sh
open build/MagicPinch.app
```

On first launch, grant access under **System Settings > Privacy & Security >
Accessibility**. The app is ad-hoc signed, so macOS forgets that grant after
every rebuild: remove MagicPinch from the list and add it again.

The menu-bar icon offers an on/off toggle, sensitivity levels, and Launch at
Login.

## How it works

- `Sources/Multitouch.swift` reads raw finger positions from Apple's private
  `MultitouchSupport` framework (resolved at runtime with `dlsym`) and tracks
  Magic Mouse connect / disconnect.
- `Sources/PinchRecognizer.swift` decides when two fingers are pinching rather
  than scrolling, and posts magnify gesture events. Tuning constants are at
  the top of the class.
- `Sources/main.swift` is the menu-bar app, plus an event tap that swallows
  the scroll events the mouse emits during a pinch.
- `Sources/Icons.swift` draws the app icon and menu-bar icon in code.

Because it depends on an undocumented framework and synthesized gesture
events, a macOS update could break it, and it cannot ship on the App Store.

## Diagnostics

```bash
BIN=build/MagicPinch.app/Contents/MacOS/MagicPinch
$BIN --list-devices     # multitouch devices and which count as a Magic Mouse
$BIN --selftest         # checks the synthesized event is read as a magnify
```

Device attach/restart and pinch begin/end are always written to the system
log, which helps when pinching stops working:

```bash
log show --last 1h --predicate 'subsystem == "local.magicpinch"'
```

Launch with `--debug` to log pinch begin/end to stderr, and add `--frames` to
log every touch frame:

```bash
open build/MagicPinch.app --stderr /tmp/magicpinch.log --args --debug
```
