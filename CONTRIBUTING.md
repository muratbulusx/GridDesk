# Contributing to GridDesk

Thanks for your interest! Bug reports, ideas and pull requests are all welcome.

## Reporting bugs

Open an [issue](https://github.com/muratbulusx/GridDesk/issues) and include:

- your macOS version and Mac model (Apple silicon or Intel),
- the GridDesk version (menu bar → About GridDesk),
- steps to reproduce, and what you expected instead,
- your display setup if it's related to layout (resolution, scaling, number of displays).

If Finder's desktop icons go missing, you can always bring them back with
`defaults delete com.apple.finder CreateDesktop; killall Finder`.

## Development

Requirements: macOS 14+, Xcode 16 or later.

```sh
swift build                 # build
swift test                  # run the GridDeskCore unit tests
./scripts/build-app.sh      # assemble dist/GridDesk.app
./scripts/install.sh        # build, install to /Applications and launch
```

Project layout:

- `Sources/GridDeskCore`: pure, testable logic (grid metrics, layout engine, layout storage). No AppKit UI.
- `Sources/GridDesk`: the AppKit menu-bar app (desktop window, icons, menus, Finder integration).
- `Tests/GridDeskCoreTests`: unit tests for `GridDeskCore`.
- `Resources/`: app icon and `en.lproj` / `tr.lproj` localizations.
- `scripts/`: build, install, uninstall and icon scripts.

Note: running the app hides Finder's desktop icons until you quit it.

## Pull requests

- Keep each PR focused on one change, and describe what it does and why.
- Put layout logic in `GridDeskCore` and add tests for it.
- Make sure `swift test` and `./scripts/build-app.sh` pass.
- Add any new user-facing strings to both `Resources/en.lproj` and `Resources/tr.lproj`.
- Follow the existing code style (Swift 6 strict concurrency, 4-space indentation).

By contributing you agree that your contributions are licensed under the [MIT License](LICENSE).

## Debugging tips

- `kill -USR1 $(pgrep -x GridDesk)` writes `debug-snapshot.png` (the icon layer over the wallpaper) and
  `debug-layout.txt` (grid metrics and every item's cell) to `~/Library/Application Support/GridDesk/`.
  Attach both to bug reports about layout problems.
- Demo mode shows any folder instead of the Desktop, off screen and without touching Finder:
  `GRIDDESK_DEMO_DIR=/path/to/folder dist/GridDesk.app/Contents/MacOS/GridDesk`, then send `SIGUSR1`
  to get a picture (written into that folder).
- `scripts/screenshots.sh <work folder>` takes the pictures for `README.md` and `README.tr.md` (`docs/en`, `docs/tr`).
  Change both pages together.
