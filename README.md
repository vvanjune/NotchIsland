# NotchIsland

**English** · [简体中文](README.zh-CN.md)

Control music, move files between apps and find something you copied earlier, all from the top of your Mac display. NotchIsland is a native SwiftUI and AppKit app for macOS 14 or later. On displays without a notch, choose an attached panel or a floating pill.

![Music controls with Album Glow and a sample track](docs/screenshots/music-en.png)

## Using the island

- **Music** · Click the notch to see the current track. Seek, skip or pause without switching apps. Available controls depend on the player. Choose Obsidian, Album Glow or Liquid Glass in Appearance.
- **Shelf** · Drag a file toward the notch, switch apps, then drag it out again. Use the context menu to preview a file, reveal it in Finder or send it via AirDrop.
- **Clips** · Search recent text, links, files and images. Pin items to keep them when clearing history. Click a card to copy it again.

![Clipboard search and filters with example entries](docs/screenshots/clipboard-en.png)

Screenshots show the app with sample content.

## Build and run

Use a Mac with Xcode and a Swift 6 toolchain. Select Xcode as the active developer directory before building.

```sh
git clone https://github.com/vvanjune/NotchIsland.git
cd NotchIsland
bash Scripts/build_app.sh
open build/NotchIsland.app
```

The script creates a locally signed app. To keep it, quit the app and move it to Applications before enabling **Open at login**. Run tests with `swift test`.

**Switch to English** · Open the notch, click the gear, then choose **通用 → 界面语言 → English**. The default is Simplified Chinese. The app remembers your choice.

## Permissions and data

Playback uses the system MediaRemote interface and integrations with Music and Spotify. macOS may ask for Automation permission. MediaRemote is a private system interface and may change across macOS versions.

Clipboard history and shelf metadata are stored locally under `~/Library/Application Support/NotchIsland/`. The privacy filter skips known sensitive pasteboard types, but apps may copy secrets as plain text. Clear sensitive entries manually. The shelf references existing files and creates local copies of dropped text and image data.

See [third-party notices](THIRD_PARTY_LICENSES.md) for the bundled MediaRemoteAdapter.
