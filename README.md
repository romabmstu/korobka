<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Korobka icon">
</p>

<h1 align="center">Korobka</h1>

<p align="center">
  <b>Archives from a Mac that open properly on Windows.</b><br>
  ZIP, 7Z and RAR. Passwords. No gibberish instead of file names.<br>
  Free and open source.
</p>

<p align="center">
  <a href="https://github.com/romabmstu/korobka/releases/latest/download/Korobka.dmg"><b>Download for macOS</b></a>
  &nbsp;·&nbsp; <a href="README.ru.md">По-русски</a>
</p>

## Why

When you compress files in Finder and send them to someone on Windows, three things go wrong:

- Finder does not mark file names as Unicode, so `Отчёт.docx` may turn into gibberish.
- Letters such as `й` and `ё` are stored as two characters and fall apart.
- The archive gets `__MACOSX` and `.DS_Store`, which nobody asked for.

Korobka writes names the way Windows expects, leaves the service files out and replaces characters Windows does not allow. Your own files are not touched.

## What it does

**Packs.** Drop files, choose ZIP, 7Z, RAR or TAR.GZ, press Pack. Before you do, Korobka shows which names will change and what will be left out. It then reads the archive back to make sure it is intact.

**Protects.** Type a password or create a strong one. For ZIP, say what the archive will be opened with: 7-Zip or WinRAR (AES-256) or plain Windows Explorer (weak, but nothing to install). 7Z and RAR can hide file names too.

**Opens.** ZIP, RAR, 7Z, TAR, GZ, XZ, BZ2, ZST, ISO, CAB and more, including encrypted and split archives. Look inside, open one file or unpack only what you need. Russian names in old Windows archives are recognized automatically.

**Repairs.** Open a ZIP made in Finder and Korobka tells you what will break on Windows. *Fix* makes a clean copy.

**Works from Finder.** Select files, right-click, Services › *Zip for Windows with Korobka*.

## About RAR

Korobka creates RAR archives by itself, with AES-256 passwords, hidden file names and volumes. It stores files without compressing them, because RAR's compression method is proprietary. Photos, videos, PDF and Office files are compressed already and hardly lose anything; for the rest, 7Z is smaller.

The container is written after the [format description](https://www.rarlab.com/technote.htm) RARLAB publishes, without code from RAR or UnRAR. Archives open in WinRAR 5.0 and later and in 7-Zip. If you have RARLAB's own [rar](https://www.rarlab.com/download.htm) tool, Korobka finds it and uses it to compress.

## Install

Open `Korobka.dmg` and drag Korobka to Applications. It needs macOS 14 or later.

Korobka is not notarized by Apple, so macOS blocks the first launch. Run this once in Terminal:

```sh
xattr -dr com.apple.quarantine /Applications/Korobka.app
```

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
