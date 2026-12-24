# NotchForge

NotchForge is a macOS menu bar utility and notch panel written in Swift, SwiftUI, and AppKit. It packs a handful of everyday tools into one app, and each module can be turned off completely when you do not want it running. Everything stays on your Mac with no accounts and no telemetry. The interface supports both English and Turkish.

## The notch panel

On notched MacBooks, NotchForge sits flush inside the camera housing and stays completely hidden while closed. Moving the cursor to the notch expands it with a short, adjustable open and close delay. On external displays without a notch, it floats as a dark pill near the top edge.

Inside the expanded panel you get four tabs:

- Media controls for Spotify, Apple Music, and browser playback (Chrome, Safari, Brave, Arc, Edge, Firefox), including YouTube thumbnails when available.
- A drag-and-drop shelf for files, images, links, and snippets. Dragging a file near the top of the screen opens the shelf automatically.
- Quick controls with CPU, RAM, and battery readouts, mic mute, Keep Awake, link cleaning, one-click cache cleaning, screen OCR, and a focus timer.
- A camera mirror that starts only while the Mirror tab is open and stops as soon as you switch tabs or close the panel.

If you prefer small Live Activity wings next to the notch while media is playing or a timer is running, you can turn them on in Settings under Dynamic Island. By default they stay off. You can also hide the panel on fullscreen Spaces.

## Modules

Every module can be toggled individually in Settings or switched with presets (Full Suite, Minimal, Developer, Creator, Island Only). Turning a module off stops its timers, event taps, and background polling.

### System and power monitor

The menu bar popover opens to a dark card view modeled around quick hardware checks. For power and battery it tracks charge percentage, battery temperature, system and battery wattage, estimated remaining time, cycle count, health percentage, and a rolling graph of recent charge and power draw. An expandable row lists the apps currently using the most CPU. The system tab shows live CPU, memory, optional GPU, and network throughput.

### Audio

Switch default input and output devices, adjust master output volume, mute or unmute the microphone, and block Apple Music from opening on its own when headphones connect. Active apps outputting audio are marked with a live indicator. Music and Spotify expose working per-app volume sliders directly.

### Windows and Dock

Window management covers edge dragging, a multi-Space open window list, optional quit-on-last-window-close, and global tiling shortcuts:

| Action | Shortcut |
| --- | --- |
| Left half | `Option+Command+Left` |
| Right half | `Option+Command+Right` |
| Top half | `Option+Command+Up` |
| Bottom half | `Option+Command+Down` |
| Top left / Top right | `Control+Command+Left` / `Right` |
| Bottom left / Bottom right | `Control+Shift+Command+Left` / `Right` |
| Maximize | `Option+Command+F` |
| Maximize height | `Control+Option+Shift+Up` |
| Make larger / Make smaller | `Control+Option+Shift+Right` / `Left` |
| Center | `Option+Command+C` |
| Restore previous size | `Control+Option+Delete` |
| Next / Previous display | `Control+Option+Command+Right` / `Left` |

Center half, thirds, two-thirds, and almost maximize are available from the menu bar popover.

Two extra window features can be toggled independently:

- `Command+Tab` replacement that lists individual open and minimized windows across Spaces. Use `Tab`, `Shift+Tab`, or the arrow keys to move, `W` to close a window, `M` to minimize or restore it, and `Esc` to cancel. Turn it off to fall back to standard macOS app switching.
- Dock hover previews that show open windows when you rest the cursor on an app icon, including when the Dock is set to auto-hide. For Safari, Chrome, Brave, Arc, and Edge, the preview also lists open tabs so you can jump straight to one.

### Mouse, keyboard, and sleep

Discrete external mouse wheels can be inverted or smoothed on both vertical and horizontal axes without changing trackpad scrolling. You can also turn off mouse acceleration, assign actions to extra side buttons (3 and 4), prevent display sleep with Keep Awake presets, and expand text snippets such as `;date`, `;iso`, `;time`, and `;shrug`.

### Clipboard and links

NotchForge keeps a local clipboard history with pinning and search-friendly single-line previews, skipping entries flagged as concealed or transient by password managers. It includes a plain-text paste command and a link cleaner that strips common tracking query parameters (`utm_*`, `fbclid`, `gclid`, `si`, `igshid`, and similar) automatically or on demand.

### Screen capture and OCR

Grab an area, a window, or the full screen and copy the result to your clipboard and optionally the notch shelf. Screen OCR runs macOS Vision locally for English and Turkish text recognition and copies what it finds straight to the clipboard.

### RAM and cache cleaner

Shows how much memory is currently in cached files, purgeable pages, and free memory using Mach `host_statistics64`. Flushing RAM runs `/usr/sbin/purge` (with an optional DNS flush) through the normal macOS administrator or Touch ID prompt. On disk, it scans and clears user app caches, browser caches, logs, temporary files older than 10 minutes, and opt-in developer caches (`DerivedData`, SwiftPM, Homebrew, npm, pip) while skipping protected system and iCloud folders, personal directories, and symlinks pointing outside the cache root.

## Requirements

- macOS 14 Sonoma or later
- To build from source: Swift 6 and Apple Command Line Tools (full Xcode is not required)

## Installation

### Download the built app

Grab `NotchForge-v1.0.0-macos.zip` from the [Releases](https://github.com/furkan11ceyhan-lang/NotchForge/releases/tag/v1.0.0) page, unzip it, and move `NotchForge.app` into `/Applications`. Because the bundle is ad-hoc signed, Gatekeeper may prompt on first launch; right-click the app and choose Open, or run `xattr -cr /Applications/NotchForge.app`.

### Build from source

```bash
git clone https://github.com/furkan11ceyhan-lang/NotchForge.git
cd NotchForge

# Run unit tests (using Command Line Tools)
swift test --disable-sandbox -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing

# Build and ad-hoc sign build/NotchForge.app
./scripts/build_app.sh

# Run the headless self-test
build/NotchForge.app/Contents/MacOS/NotchForge --self-test

# Copy to /Applications and launch
./scripts/install_app.sh
```

## Permissions

Every permission is optional and tied to the features that actually use it:

- Accessibility is needed for window tiling shortcuts, the `Command+Tab` switcher, Dock hover previews, mouse scroll rules, and text snippets. If you replace the app bundle after an update, macOS may keep the old toggle switched on while revoking trust; turn NotchForge off and back on in System Settings under Privacy & Security > Accessibility.
- Screen Recording is used for screenshots, OCR, and live window thumbnails inside the switcher and Dock previews. Without it, window previews fall back to app icons instead of prompting you unexpectedly.
- Camera is only touched while the Mirror tab inside the notch panel is open.
- Microphone lets the app read and toggle input mute state.
- Automation is used optionally to read track metadata and open tabs from Spotify, Apple Music, and supported browsers.
