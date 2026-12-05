# Mac Cache Cleaner

Two small tools that find and clear caches on macOS: caches that apps and dev tools rebuild on their own.

- **Cache Cleaner.app**: a menu bar app. The ✨ icon shows how much cache can be cleared. Click it to pick caches and clean them.
- **`clean-mac-cache`**: the same thing as an interactive terminal command.

## What it cleans

| Group | Caches |
|---|---|
| Build tools | Gradle, Android, pip, npm, Yarn & pnpm, Bun, uv, Go, CocoaPods, Homebrew |
| Xcode | DerivedData, Xcode caches, simulator caches, old iOS device symbols, unavailable simulators |
| Browsers | Chrome (incl. profile code/GPU/service-worker caches), Safari*, Firefox |
| Apps | VS Code, Slack, Spotify (streaming cache only), Discord, Zoom, WhatsApp*, Telegram* |
| Docker | Unused images and build cache (containers and volumes are kept) |

\* Needs macOS permission. WhatsApp and Telegram show up after you allow "access data from other apps". Safari needs Full Disk Access.

It never touches your files, bookmarks, passwords, chat media or offline downloads, only the cache folders listed in the source.

If an app that uses a cache is open, that cache starts unticked with a "quit it first" warning.

## Download

Grab `Cache-Cleaner.zip` from the [latest release](../../releases/latest), unzip it and move **Cache Cleaner.app** to Applications. Works on Apple silicon and Intel Macs with macOS 14 or later.

The app isn't notarized by Apple, so macOS blocks it the first time. To allow it, try to open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**. Or run:

```bash
xattr -dr com.apple.quarantine "/Applications/Cache Cleaner.app"
```

## Build from source

Requires macOS 14+ and the Xcode Command Line Tools (`xcode-select --install`).

**Menu bar app**: builds and installs into `~/Applications`:

```bash
CacheCleaner/build.sh
open ~/Applications/"Cache Cleaner.app"
```

Use the ⋯ menu in the panel to turn on **Open at Login** or to quit.

**Terminal command**:

```bash
mkdir -p ~/.local/bin
cp clean-mac-cache.sh ~/.local/bin/clean-mac-cache
clean-mac-cache            # interactive: ↑/↓ move, space select, a all, enter clean, q quit
clean-mac-cache --dry-run  # only show sizes
clean-mac-cache -y         # clear everything not in use, without asking
```

## Adding a cache

Add an entry to the `targets` list at the top of `CacheCleaner/CacheCleaner.swift` and to `TARGETS` at the top of `clean-mac-cache.sh`, then rebuild/reinstall.

## Notes

- The app is ad-hoc signed for your own Mac. macOS asks for its permissions again after each rebuild.
- Some apps may be a little slower the first time after a clean while they rebuild their caches.
