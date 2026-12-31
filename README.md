<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Korobka icon">
</p>

<h1 align="center">Korobka</h1>

<p align="center">
  <b>An archiver for the Mac: ZIP, 7Z and RAR.</b><br>
  Passwords, volumes, and file names that survive the trip to Windows.<br>
  Free and open source.
</p>

<p align="center">
  <a href="https://github.com/romabmstu/korobka/releases/latest/download/Korobka.dmg"><b>Download for macOS</b></a>
  &nbsp;·&nbsp; <a href="README.ru.md">По-русски</a>
</p>

<p align="center">
  <img src="docs/window.png" width="840" alt="A new archive with a password in Korobka">
</p>

## Why

When you compress files in Finder and send them to someone on Windows, three things go wrong:

- Finder does not mark file names as Unicode, so `Отчёт.docx` may turn into gibberish.
- Letters such as `й` and `ё` are stored as two characters and fall apart.
- The archive gets `__MACOSX` and `.DS_Store`, which nobody asked for.

Korobka writes names the way Windows expects, leaves the service files out and replaces characters Windows does not allow. Your own files are not touched.

## How it works

Drop files or an archive on the window.

**Files become an archive.** On the left is everything that goes in; take out what you do not need. On the right are the name, format, password and folder. Press *Create Archive*, and the finished archive opens in the same window, ready to share or show in Finder.

**An archive opens.** Press Space to look at a file, double-click to open it, or drag it out to Finder. *Unpack All* takes care of the rest.

## Right-click menu

Right-click a file in Finder:

- ordinary files and folders get *Compress to ZIP with Korobka* and *New Archive in Korobka…*;
- archives get *Unpack with Korobka* and *Open in Korobka*.

Compressing and unpacking need no window; the result appears next to the original. macOS asks you to switch the menu on once: the link is in Korobka's empty window and in its settings.

## What it does

- **Creates** ZIP, 7Z, RAR and TAR.GZ, and splits large archives into parts.
- **Opens** ZIP, RAR, 7Z, TAR, GZ, XZ, BZ2, ZST, ISO, CAB and more, including encrypted and split ones.
- **Protects with a password** and checks it: Korobka tries to open every new archive without the password. If that works, the archive is deleted and you see an error.
- **Prepares names for Windows** without settings or questions. If a name had to change, the list shows it.
- **Reads Russian names** in old Windows archives.
- **Fixes** archives from Finder whose names would turn into gibberish on Windows.

## Which password to choose

| Format | Opens with | File names without the password |
| --- | --- | --- |
| ZIP, strong encryption | 7-Zip, WinRAR | visible |
| ZIP, simple encryption | Windows Explorer, 7-Zip, WinRAR | visible |
| 7Z or RAR | 7-Zip, WinRAR | hidden |

Simple ZIP encryption can be cracked, so use another kind for anything important. A password protects files: an empty folder has nothing to protect, and Korobka will say so.

## About RAR

Korobka creates RAR archives by itself, with AES-256 passwords, hidden file names and volumes. It stores files without compressing them, because RAR's compression method is proprietary. Photos, videos, PDF and Office files are compressed already and hardly lose anything; for the rest, 7Z is smaller.

The container is written after the [format description](https://www.rarlab.com/technote.htm) RARLAB publishes, without code from RAR or UnRAR. Archives open in WinRAR 5.0 and later and in 7-Zip. If you have RARLAB's own [rar](https://www.rarlab.com/download.htm) tool, Korobka finds it and uses it to compress.

## Install

Open `Korobka.dmg` and drag Korobka to Applications. It needs macOS 14 or later.

Korobka is not notarized by Apple, so macOS blocks the first launch. Open System Settings › Privacy & Security and click *Open Anyway*; you only need to do it once. Or do the same with one command in Terminal:

```sh
xattr -dr com.apple.quarantine /Applications/Korobka.app
```

After an update, open Korobka once to bring the right-click menu back. macOS will ask for access to your folders again: without Apple's notarization, it treats every version as a new app.

To check that a download was built from this repository:

```sh
gh attestation verify Korobka.dmg -R romabmstu/korobka
```

## Build

```sh
brew install xcodegen
make build
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for details and [SECURITY.md](SECURITY.md) for how untrusted archives and passwords are handled.

## License

Korobka is available under the [MIT License](LICENSE). It includes [7-Zip](Vendor/7zip) by Igor Pavlov, licensed under the GNU LGPL with the unRAR restriction.
