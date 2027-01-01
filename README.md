<img src="docs/assets/icon.png" width="96" height="96" alt="">

# Korobka

A Mac archiver for people who send files to Windows. ZIP, 7Z and RAR, with file names that stay readable and passwords that have been tested.

[Download for macOS](https://github.com/romabmstu/korobka/releases/latest/download/Korobka.dmg) or see [how it works](https://romabmstu.github.io/korobka/). [По-русски](README.ru.md)

![The same folder compressed by Finder and by Korobka, as Windows Explorer shows it](docs/assets/names-en.gif)

## What is wrong with archives from Finder

Finder writes file names in UTF-8 but does not set the flag that says so (bit 11 of the general purpose bit flag). Explorer then reads them in the DOS code page of the system, and `Résumé.pdf` becomes `Re╠üsume╠ü.pdf`. With Cyrillic, nothing is left of the name at all.

There are two smaller problems. macOS stores `é` as `e` plus a combining accent, so even programs that guess the encoding show the name in pieces. And every archive carries a `__MACOSX` folder and `.DS_Store` files.

Korobka sets the flag, composes the characters (NFC), leaves the service files out and replaces characters that Windows does not allow in names. If a name had to change, the list shows it. Files on your disk are not touched.

## Features

- Creates ZIP, 7Z, RAR and TAR.GZ, and splits large archives into volumes.
- Opens ZIP, RAR, 7Z, TAR, GZ, XZ, BZ2, ZST, ISO, CAB and other formats. A single file can be previewed with the space bar or dragged out to Finder.
- Adds Compress, Unpack and Open to the right-click menu in Finder. Compressing and unpacking run without a window.
- Recognizes CP866 and Windows-1251 names in old archives from Windows.
- Makes a fixed copy of an archive that Finder has made unreadable.

![Compressing and unpacking from the right-click menu](docs/assets/menu-en.gif)

## Passwords

| Format | Opens with | File names without the password |
| --- | --- | --- |
| ZIP, AES-256 | 7-Zip, WinRAR | visible |
| ZIP, ZipCrypto | Explorer, 7-Zip, WinRAR | visible |
| 7Z, RAR | 7-Zip, WinRAR | hidden |

Every new archive is opened once without its password. If that works, the archive is deleted and you get an error. A folder without files has nothing to encrypt: a ZIP made of it opens without any password. Korobka says so in advance.

ZipCrypto is weak. It is there only because Explorer supports nothing else.

## RAR

Korobka writes RAR 5.0 by itself, after the [description of the format](https://www.rarlab.com/technote.htm) by RARLAB and without code from RAR or UnRAR: AES-256, encrypted headers, volumes. The compression method is proprietary, so files are stored as they are. If RARLAB's [rar](https://www.rarlab.com/download.htm) is installed, Korobka uses it and the archives are compressed.

## Install

```sh
brew tap romabmstu/korobka https://github.com/romabmstu/korobka
brew install --cask romabmstu/korobka/korobka
```

Or download [Korobka.dmg](https://github.com/romabmstu/korobka/releases/latest/download/Korobka.dmg) and drag the app to Applications. It is not notarized by Apple, so macOS blocks the first launch. Allow it in System Settings, Privacy & Security, or run

```sh
xattr -dr com.apple.quarantine /Applications/Korobka.app
```

The right-click menu has to be switched on once: the link is at the bottom of the empty window.

macOS 14 or later, Apple silicon and Intel. To check that a download comes from this repository, run `gh attestation verify Korobka.dmg -R romabmstu/korobka`.

## Updates

Korobka updates itself. While it is open, it checks for a new version once an hour, downloads it and installs it when you quit. To get it at once, click Restart Now at the bottom of the window. You can check by hand in the Korobka menu and turn updates off in Settings.

Only versions signed with the keys of the project are installed. Versions 0.1.1 and older cannot update and have to be replaced by hand once.

## Security

Archives are parsed by 7-Zip in a separate process and unpacked to a private folder. Before the files reach you, Korobka removes links that lead outside, clears unsafe permissions and passes on the quarantine mark. Passwords go through standard input. The app uses the network only for updates. The details and known limitations are in [SECURITY.md](SECURITY.md).

## Building

Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen) are required.

```sh
make build
```

The first build also compiles 7-Zip from source and takes a few minutes. [CONTRIBUTING.md](CONTRIBUTING.md) describes the layout of the code.

## Support

Korobka is free. If it has been useful, you can send any amount:

| Currency | Network | Address |
| --- | --- | --- |
| USDT | Tron (TRC-20) | `TNxyTAuSRBcLpCbfTURjDiJHdhFjQHwBnd` |
| USDT | Ethereum (ERC-20) | `0xf080C9113c0D2Ba28b1cF23adbbEc7Aafe907D35` |
| Bitcoin | Bitcoin | `bc1q6exu9tgl2d29z9t3eczksjj4e4jrqwnd7zt22l` |

Use only the network shown: coins sent on another one cannot be returned.

## License

[MIT](LICENSE). The app contains [7-Zip](Vendor/7zip) by Igor Pavlov under the GNU LGPL with the unRAR restriction.
