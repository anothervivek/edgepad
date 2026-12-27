<p align="center">
  <img src="docs/images/logo.png" width="112" alt="EdgePad logo" />
</p>

<h1 align="center">EdgePad</h1>

<p align="center">
  <b>Hold one key and the edges of your trackpad become controls.</b><br/>
  Volume · brightness · your own buttons · video skip · every edge can be changed
</p>

<p align="center">
  <img alt="macOS" src="https://img.shields.io/badge/macOS-14%20or%20later-111?logo=apple" />
  <img alt="Windows" src="https://img.shields.io/badge/Windows-10%20%2F%2011-111" />
  <img alt="Liquid Glass" src="https://img.shields.io/badge/Liquid%20Glass-macOS%2026%2B-7c3aed" />
  <img alt="Runs locally" src="https://img.shields.io/badge/runs-100%25%20on%20your%20computer-1fb6c1" />
</p>

<p align="center">
  <a href="https://github.com/anothervivek/edgepad/releases/latest/download/EdgePad.dmg"><img alt="Download for macOS" src="https://img.shields.io/badge/Download-macOS-1fb6c1?style=for-the-badge&logo=apple&logoColor=white" /></a>
  <a href="https://github.com/anothervivek/edgepad/releases/latest/download/EdgePad.exe"><img alt="Download for Windows" src="https://img.shields.io/badge/Download-Windows%2010%20%2F%2011-1fb6c1?style=for-the-badge" /></a>
  <br/><sub>Apple silicon and Intel · Windows needs a Precision Touchpad · <a href="https://github.com/anothervivek/edgepad/releases">all releases</a></sub>
</p>

<p align="center">
  <img src="docs/images/hero.png" width="760" alt="EdgePad: the trackpad picture and the buttons on its top edge" />
</p>

Hold **⌘** on a Mac or **Ctrl** on Windows (either side), then slide along an edge. Let go and it is a normal trackpad again. The middle of the trackpad and shortcuts such as ⌘C keep working as usual.

## Highlights

- 🔊 **Volume and brightness under your finger.** Slide the right edge for volume and the left for brightness.
- 🎛️ **Your own buttons.** Up to 8 on an edge: open an app or website, press a shortcut, or run a built-in action.
- ⏩ **Slides that repeat.** Skip through video, or switch tracks, tabs or desktops, zoom, undo, or use your own pair of actions.
- 🎨 **Everything can be changed.** Click an edge in the app to choose what it does. Pick the key to hold, the edge size and the sensitivity.
- 🪟 **Liquid Glass on the Mac.** The overlay floats over your desktop as glass strips with a small readout.
- 🔒 **Private.** No account and no tracking. Your setup stays on your computer.

## A closer look

<table>
  <tr>
    <td width="50%"><img src="docs/images/overlay.png" alt="The overlay while the volume is changing" /><br/><sub><b>Overlay.</b> Shows while you hold the key.</sub></td>
    <td width="50%"><img src="docs/images/general.png" alt="General settings" /><br/><sub><b>General.</b> Key, edge size, sensitivity and a built-in test.</sub></td>
  </tr>
</table>

## Install

### Mac

1. [Download the DMG](https://github.com/anothervivek/edgepad/releases/latest/download/EdgePad.dmg), open it and drag **EdgePad** into **Applications**.
2. The app isn't notarized by Apple yet, so macOS blocks it the first time. Open **System Settings › Privacy & Security**, scroll down and choose **Open Anyway**. If macOS says it is damaged, run `xattr -dr com.apple.quarantine /Applications/EdgePad.app` once in Terminal.
3. Hold ⌘: the pill at the top right of the window turns green.

**Permission.** Volume, brightness, mute, Show Desktop, Mission Control, and opening apps and websites need none. Shortcuts, video skipping and track controls press keys for you, so macOS wants EdgePad added under **Privacy & Security › Accessibility** (newer versions call it *System & App Protection Override*). That gives an app full control of your Mac, so add it only if you want those actions. It has to be added again after each update.

### Windows

1. [Download EdgePad.exe](https://github.com/anothervivek/edgepad/releases/latest/download/EdgePad.exe) and open it. There is nothing to install; it stays in the system tray.
2. The app isn't signed, so SmartScreen may say *Windows protected your PC*. If you got it from this repository or built it yourself, choose **More info › Run anyway**.

It needs a **Precision Touchpad** (Settings › Bluetooth & devices › Touchpad says so) and can't act while an administrator window is in front. The Windows version passes its logic tests but has not been tried on a real PC yet: please [report](https://github.com/anothervivek/edgepad/issues) anything odd.

## Default setup

| Edge | What it does |
| --- | --- |
| Right | Volume |
| Left | Brightness |
| Top | Five buttons. Slide to one and lift to run it; slide away to cancel |
| Bottom | Skip through video. Slide to repeat, or tap either end once |

## Build from source

```bash
git clone https://github.com/anothervivek/edgepad.git
cd edgepad
mac/build.sh   # makes dist/EdgePad.dmg (needs Xcode or its Command Line Tools, with the macOS 26 SDK or later)
mac/test.sh    # logic tests
```

On Windows, run `windows\build.bat`. It uses the compiler that comes with Windows and makes `windows\EdgePad.exe`.

| Folder | What's in it |
| --- | --- |
| `mac/` | The Mac app (Swift, SwiftUI) and its tests |
| `windows/` | The Windows app (C#, .NET Framework 4) and its tests |
| `assets/` | The icon, and the script that draws it |

The Mac app reads the trackpad and sets the brightness through private macOS frameworks, so it can't go on the Mac App Store and a macOS update could break it.

## License
[MIT](LICENSE)

---
Made with ❤️ by [@anothervivek](https://anothervivek.com). Feedback and anything else: hello@anothervivek.com
