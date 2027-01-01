<p align="center">
  <img src="docs/icon.png" width="112" height="112" alt="GridDesk icon">
</p>

<h1 align="center">GridDesk</h1>

<p align="center"><b>English</b> · <a href="README.tr.md">Türkçe</a></p>

<p align="center">A Windows-style desktop for macOS: icons start at the top left, snap to a real grid and stay where you put them.<br>Plus a panel to convert files, keep the Mac awake, watch the system, network and sound, and switch the firewall.</p>

<p align="center">
  <a href="https://github.com/muratbulusx/GridDesk/actions/workflows/ci.yml"><img src="https://github.com/muratbulusx/GridDesk/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="https://github.com/muratbulusx/GridDesk/releases/latest"><img src="https://img.shields.io/github/v/release/muratbulusx/GridDesk" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-blue" alt="macOS 14+">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT License"></a>
</p>

<p align="center"><b><a href="https://github.com/muratbulusx/GridDesk/releases/latest">Download for macOS</a></b></p>

<p align="center"><img src="docs/en/hero.webp" width="840" alt="Sample desktop with GridDesk: icons in columns from the top left, and the System panel open"></p>

GridDesk is a small, open-source menu bar app. It replaces the icons Finder draws on the desktop with its own grid. New files take the first free cell, dragged icons snap into place, and changing the icon size never shuffles your layout. Your files stay where they are; only the way they are shown changes.

## The desktop

- **Top-left, column-major grid:** icons fill the first column from top to bottom, then the next column.
- **Drag and snap:** drop an icon anywhere and it snaps to the nearest free cell.
- **New files fill the first free cell** from the top-left instead of landing at random.
- **Auto Arrange** and **Arrange By** Name, Kind, Date or Size, plus a one-off **Clean Up**.
- **Longer labels:** choose 1 to 5 lines per label.
- **Item info** under the label (for example a file's size or a folder's item count), like Finder's "Show item info".
- **Colour tags like Finder:** tagged folders are painted in their tag colour, and the context menu has Finder's row of tag dots.
- **Finder-style file actions:** open, Open With, Quick Look, rename, move to Trash, Get Info, Compress, Duplicate, Make Alias, Share, copy/paste and new folder. New files appear right next to the original.
- **Undo for everything:** <kbd>⌘</kbd><kbd>Z</kbd> takes back moved icons, sorting, renames, copies, moves, tags and files sent to the Trash.
- **Careful with your files:** copying never overwrites anything, a failed copy leaves no half-written file behind, and you are told when something goes wrong.
- **Progress in the menu bar:** long copies and Compress show a percentage next to the GridDesk icon.
- **Drag in and out:** drop files, browser pictures or mail attachments from other apps onto the desktop, or drag desktop icons into other apps and Finder windows.
- **Safe by design:** Finder's icons come back when you quit GridDesk, and a watchdog restores them if GridDesk crashes.
- English and Turkish interface.

### Why not Finder?

- **Icons pile up on the right.** Finder anchors the desktop to the top-right corner. There's no option to start from the left.
- **New files land wherever they like.** They often appear far from your other icons or on top of them.
- **Changing icon size or spacing reshuffles everything.** Finder stores pixel positions, so a different grid breaks a careful layout.
- **Labels are cut short.** Long file names are truncated to two lines.

## Convert files with a right-click

<p align="center"><img src="docs/en/convert.webp" width="640" alt="Right-click menu of a video with Convert To open: MOV, GIF, MP3, M4A, WAV"></p>

Right-click a file and choose **Convert To**. Only formats that make sense for that file appear, and everything happens on your Mac.

| From | To |
| --- | --- |
| Word, text, Markdown, HTML | PDF, Word, plain text |
| Excel, CSV | PDF, Excel, CSV |
| PowerPoint | PDF, one picture per slide |
| PDF | Word (text only), plain text, pictures |
| Pictures | PDF, JPEG, PNG, HEIC, WebP, TIFF; several into one PDF |
| Videos | MP4, MOV, GIF, or only the sound |
| Sound | MP3, M4A, WAV, FLAC |

Some formats need Microsoft Office or `ffmpeg`, see [Limitations](#limitations).

In Finder windows it is under **Services → Convert with GridDesk**, and in Terminal: `GridDesk --convert pdf report.docx`.

## Everything else in one panel

Click the menu bar icon. The pictures show the real app and real measurements, with a folder of sample files. In them, only apps that come with macOS are listed, and the Security picture shows sample settings.

<table>
<tr>
<td align="center" valign="top" width="33%">
<img src="docs/en/panel-system.webp" width="270" alt="System">
<br><b>System</b><br>Processor, graphics and memory, and which apps cause the load
</td>
<td align="center" valign="top" width="33%">
<img src="docs/en/panel-network.webp" width="270" alt="Network">
<br><b>Network</b><br>Download and upload speed, the apps behind it, and a speed test
</td>
<td align="center" valign="top" width="33%">
<img src="docs/en/panel-sound.webp" width="270" alt="Sound">
<br><b>Sound</b><br>Devices, and a volume slider for every app
</td>
</tr>
<tr>
<td align="center" valign="top" width="33%">
<img src="docs/en/panel-awake.webp" width="270" alt="Awake">
<br><b>Awake</b><br>For a set time or until you switch it off, with the lid closed too
</td>
<td align="center" valign="top" width="33%">
<img src="docs/en/panel-desktop.webp" width="270" alt="Desktop">
<br><b>Desktop</b><br>Icon size, spacing, labels, sorting, and a mouse wheel that turns like in Windows
</td>
<td align="center" valign="top" width="33%">
<img src="docs/en/panel-security.webp" width="270" alt="Security">
<br><b>Security</b><br>Firewall, stealth mode and Screen Sharing, and whether macOS's other protections are on
</td>
</tr>
</table>

## Install

1. Download the latest `GridDesk-x.y.z.zip` from [Releases](https://github.com/muratbulusx/GridDesk/releases/latest).
2. Unzip it and move **GridDesk.app** to `/Applications`.
3. **First launch:** GridDesk is not notarized by Apple, so macOS blocks it the first time. Try to open it once, then go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. (On macOS 14 you can also right-click the app and choose **Open**.) Or run:

   ```sh
   xattr -dr com.apple.quarantine /Applications/GridDesk.app
   ```

4. When macOS asks whether GridDesk may access your **Desktop folder**, click **Allow**. GridDesk needs this to show your desktop files.
5. On first run GridDesk may ask to control **Finder**. It uses this once to read Finder's current icon positions so your existing layout is kept. Declining is fine; your icons are then arranged from the top-left.

Requires macOS 14 Sonoma or later. Apple silicon and Intel are both supported (universal binary).

## Build from source

You need Xcode 16 or later (or a matching Swift toolchain) on macOS 14+.

```sh
git clone https://github.com/muratbulusx/GridDesk.git
cd GridDesk
./scripts/install.sh      # builds dist/GridDesk.app, installs it to /Applications and launches it
swift test                # runs the unit tests
```

Other scripts:

| Script | What it does |
| --- | --- |
| `./scripts/build-app.sh [--universal] [--debug]` | Builds `dist/GridDesk.app` and `dist/GridDesk-<version>.zip`. Set `CODESIGN_IDENTITY` to sign with your own certificate (ad-hoc by default). |
| `./scripts/install.sh` | Builds, quits a running copy, installs to `/Applications` (or `~/Applications`) and opens it. |
| `./scripts/uninstall.sh` | Quits GridDesk, restores Finder's icons, and removes the app, its layout and its preferences. |
| `./scripts/screenshots.sh <folder>` | Takes the pictures on this page in both languages. |
| `swift scripts/make-icon.swift --png docs/icon.png` | Redraws the app icon (`Resources/AppIcon.icns`). |

The version number lives in the `VERSION` file.

## Usage

GridDesk behaves like the desktop you already know:

| Action | How |
| --- | --- |
| Open | Double-click, or <kbd>⌘</kbd><kbd>O</kbd> |
| Rename | <kbd>Return</kbd> or <kbd>F2</kbd> |
| Get Info | <kbd>⌘</kbd><kbd>I</kbd> (right-click menu) |
| Duplicate | <kbd>⌘</kbd><kbd>D</kbd> (right-click menu) |
| Move to Trash | <kbd>⌘</kbd><kbd>⌫</kbd> |
| Quick Look | <kbd>Space</kbd> |
| Select all | <kbd>⌘</kbd><kbd>A</kbd> |
| Copy / paste files | <kbd>⌘</kbd><kbd>C</kbd> / <kbd>⌘</kbd><kbd>V</kbd> |
| Move copied files here | <kbd>⌥</kbd><kbd>⌘</kbd><kbd>V</kbd> |
| Undo / redo | <kbd>⌘</kbd><kbd>Z</kbd> / <kbd>⇧</kbd><kbd>⌘</kbd><kbd>Z</kbd> |
| New folder | <kbd>⇧</kbd><kbd>⌘</kbd><kbd>N</kbd> |
| Move the selection | Arrow keys |
| Move icons | Drag; they snap to the grid |
| Copy instead of move (when dragging files in) | Hold <kbd>⌥</kbd> while dropping |
| More actions | Right-click an icon or the empty desktop |

## Menu bar settings

Click the GridDesk icon in the menu bar to open the panel. Right-click it for the menu:

- **Arrange By:** Name, Kind, Date or Size
- **Auto Arrange:** keep icons sorted automatically
- **Clean Up:** close gaps once, keeping the current order
- Note: while **Auto Arrange** is on, any file change re-sorts the whole desktop. Turn it off to place icons by hand.
- **Icon Size**, **Spacing**, **Label Lines** (1–5) and **Text Size**
- **Show Item Info**
- **Open Desktop Folder**
- **Launch at Login**
- **Reset Settings**
- **About GridDesk** and **Quit GridDesk**

## How it works

- GridDesk hides Finder's own desktop icons with
  `defaults write com.apple.finder CreateDesktop -bool false` and draws its own icons in a transparent window at the same level as Finder's desktop icons.
- **Quitting GridDesk** (menu bar → Quit GridDesk) turns Finder's desktop icons back on.
- A small **watchdog** restores Finder's icons if GridDesk crashes or is force-quit.
- Your layout is saved as **grid cells (column, row)**, not pixel positions, in
  `~/Library/Application Support/GridDesk/layout.json`. Changing icon size or spacing never shuffles your icons.
- Files are never moved or modified by the layout. GridDesk only reads `~/Desktop` and performs the file actions you ask for.

## Restoring Finder's icons manually

If Finder's desktop icons are ever missing and GridDesk isn't running, run this in Terminal:

```sh
defaults delete com.apple.finder CreateDesktop; killall Finder
```

## Limitations

- **Main display only.** In v1, icons are shown on the main display only.
- **Desktop widgets** may be covered by icons, and clicks on the empty desktop go to GridDesk rather than to widgets underneath.
- **Stage Manager / "Click wallpaper to reveal desktop":** clicks on the wallpaper are handled by GridDesk, not Finder, so this macOS feature may behave differently while GridDesk is running.
- **Finder-only desktop features** such as Stacks, Quick Actions and the Services submenu are not available.
- **Screen Sharing** can be switched off from the panel; to switch it on, GridDesk opens the page in System Settings. Gatekeeper, FileVault and SIP are only shown, because macOS doesn't let apps change them.
- **Mouse wheel like in Windows** works for mice with a real wheel. macOS treats the surface of a Magic Mouse like a trackpad, so it stays as it is. Since macOS 27.3, choose Override System Protections for GridDesk; with Choose Apps no scrolling arrives. If macOS stops accepting the permission after an update, remove GridDesk from that list and add it again.
- **PDF to Word** keeps the text, not the layout or pictures.
- **Office files** need Microsoft Word, Excel or PowerPoint, WebP pictures need `cwebp`, and MP3, GIF and unusual video formats need `ffmpeg` (`brew install webp ffmpeg`). Formats that aren't possible on your Mac don't appear.
- GridDesk isn't notarized yet, so the first launch needs the steps described in [Install](#install).

## Privacy

GridDesk has **no analytics or telemetry** and connects to nothing by itself. Only the speed test, when you start it, talks to Apple's servers (macOS's own `networkQuality`). Changing an app's volume needs the permission System Audio Recording, because GridDesk then plays that app's sound itself; nothing is recorded. Turning the mouse wheel around needs the permission Accessibility, called System & App Protection Override since macOS 27.3. macOS describes it as full control of the Mac, because it has no smaller one for this; GridDesk receives scroll events only, no clicks and no keys, and stores none of them. When you switch something in the Security tab, macOS asks for your password in its own window; GridDesk never sees it. Everything stays on your Mac: settings are stored in macOS preferences and the layout in `~/Library/Application Support/GridDesk`.

## Uninstall

Run `./scripts/uninstall.sh`, or quit GridDesk from the menu bar, delete the app, and remove `~/Library/Application Support/GridDesk`.

## Contributing

Bug reports, ideas and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE) © 2026 muratbulusx
