# Taskbar

A Windows 11-style taskbar for macOS: a Start menu, app buttons for running and pinned apps, the
Trash, a clock with a calendar, and Show desktop, along the bottom of every display. Windows are
kept above the bar, so nothing slides underneath it.

![Taskbar along the bottom of the screen, with the Start menu open](docs/screenshots/desktop.jpg)

## Features

**App buttons**

<img src="docs/screenshots/app-buttons.png" width="600" alt="Start and the app buttons">

- Running and pinned apps, with a short line under running apps and a long blue line under the
  active one. Drag pinned buttons to reorder them.
- Click to bring an app forward, or to open it if it is pinned and not running. Click the active
  app again to minimize its only window, and once more to bring it back. Apps with several
  windows open a visual window preview popup to pick or close one.
- Hover over any running app button with open windows to see preview cards above the bar. Click a
  preview to bring that window forward, or click its close button (or middle-click) to close it.
  With optional Screen Recording access, previews show live window thumbnails and hovering a card
  peeks that window in place without stealing focus; otherwise they show app icons and window
  titles.
- Right-click for the app's windows (Show, Restore, Minimize, Close), Pin or Unpin, Show in
  Finder, Keep Windows Above Taskbar, Hide, Close Window and Quit. Close Window works like the
  windows' close buttons, so apps that live on in the menu bar, such as Docker Desktop, keep
  running; Quit quits the app.
- Unread badges, such as Mail or Slack counts, taken from the macOS Dock.

**Start menu** (shown at the top)

- Every app in /Applications, ~/Applications and /System/Applications, A to Z.
- Type to search; Return opens the first match.
- Right-click an app to pin it to the taskbar or show it in Finder.
- Taskbar Settings and Quit at the bottom.

**Trash**

The Trash sits in the tray, next to the clock, and shows whether it holds anything. Click it to
open the Trash in Finder, drop files on it to move them to the Trash, or right-click it to empty
it.

**Clock and calendar**

<img src="docs/screenshots/calendar.png" width="382" alt="The calendar above the clock">

Click the clock for a month calendar. Click the date at the top to come back to this month.

**Show desktop**

The thin strip at the far right end of the bar hides every app that has a window open. Click it
again to bring them back, with the same app in front.

**Window management**

- Windows that would go under the bar are moved and, if needed, resized to fit above it.
- Turn this off for single apps from their right-click menu or in Settings, or pause it until
  Taskbar quits.
- The bar hides itself in full-screen apps.

**Also**

- A dark look like Windows' dark mode, whatever your macOS appearance.
- An option to hide the macOS Dock. Cmd-Option-D still shows it at any time.
- Right-click an empty part of the bar, or Start, for Diagnostics, Settings, Pause Window
  Adjustment and Quit Taskbar.

## Requirements

- macOS 14 or later. Developed and tested on macOS 26.
- Xcode, to build it. It is developed with Xcode 27.2.
- Accessibility access, which Taskbar asks for on first launch.

## Installation

There is no prebuilt download yet, so Taskbar is built from source.

1. Clone the repository:

   ```sh
   git clone https://github.com/spapafot/win-taskbar.git
   cd win-taskbar
   ```

2. Build it, signed with your own Apple developer team. A free Personal Team from any Apple ID
   works. Your Team ID is in Xcode > Settings > Accounts.

   ```sh
   xcodebuild -project Taskbar.xcodeproj -scheme Taskbar -configuration Release \
     -derivedDataPath build -allowProvisioningUpdates \
     DEVELOPMENT_TEAM=YOUR_TEAM_ID build
   ```

   If the build says the bundle identifier is not available to your team, also pass
   `PRODUCT_BUNDLE_IDENTIFIER=com.yourname.Taskbar`.

   In Xcode instead: open `Taskbar.xcodeproj`, choose your team under the Taskbar target's
   Signing & Capabilities, then use Product > Archive and Distribute App > Custom > Copy App.

3. Copy the app to Applications and open it:

   ```sh
   cp -R build/Build/Products/Release/Taskbar.app /Applications/
   open /Applications/Taskbar.app
   ```

4. Give Taskbar Accessibility access when it asks: click Request Access, or turn Taskbar on in
   System Settings > Privacy & Security > Accessibility.

Taskbar has no Dock icon or menu bar menu: it is the bar. To start it when you log in, add it in
System Settings > General > Login Items.

## Settings

Right-click an empty part of the bar and choose Settings:

- **Keep windows above taskbar**, and **Pause window adjustment** until Taskbar quits.
- **Bar height** (36 to 80 pt) and **Icon size** (16 to 48 pt).
- **Window previews on hover** and **Peek window when hovering a preview**, plus an optional
  button to enable live window thumbnails via Screen Recording.
- **Hide the macOS Dock.** Your own Dock settings come back when you turn this off or quit
  Taskbar.
- **Apps excluded from window management.**

## Permissions and privacy

Taskbar needs Accessibility access to read, move and focus windows, to bring apps forward, and
to read the Dock's badges. It makes no network connections.

Screen Recording access is optional and never requested automatically: if you enable live window
thumbnails in Settings (or from the preview popup), Taskbar uses ScreenCaptureKit to snapshot
windows when you hover their taskbar icons. Without it, hover previews still work using app icons
and window titles.

Empty Trash asks Finder to empty it, so the first time macOS asks whether Taskbar may control
Finder. Nothing else uses that permission.

To show the normal arrow cursor over the bar while another app is active, Taskbar sets a private
CoreGraphics connection property. If a future macOS removes it, only the cursor is affected.

## Known limitations

- With Hide the macOS Dock on, Taskbar restarts the Dock when it starts and quits. That clears
  every app's badge until the app updates it, for example when a new message arrives.
- Show desktop hides apps rather than minimizing their windows.
- The Trash icon looks full only for the Trash in your home folder, not for items deleted from
  other drives.
- Tested on macOS 26 only.

## Uninstalling

1. Right-click the bar and choose Quit Taskbar. This puts back your Dock settings and the
   windows Taskbar moved.
2. Delete Taskbar from Applications, and remove it from Accessibility and Login Items in
   System Settings.

## Development

Run the unit tests:

```sh
xcodebuild test -project Taskbar.xcodeproj -scheme Taskbar -destination 'platform=macOS' \
  -only-testing:TaskbarTests
```

Taskbar logs to the unified log under its bundle identifier (change it here if you changed
the bundle identifier):

```sh
log stream --predicate 'subsystem == "com.spapafot.Taskbar"'
```

## License

[MIT](LICENSE)
