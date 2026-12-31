# Security

## Reporting a vulnerability

Please do not open a public issue. Use [private vulnerability reporting](https://github.com/romabmstu/korobka/security/advisories/new) instead. Only the latest release is supported.

## Design

An archive from the Internet is untrusted input, and a password is a secret. Korobka follows a few rules.

**Archives cannot write outside their folder.** Everything is unpacked into a new private folder first and moved into place only when it is complete. 7-Zip strips `..` and absolute paths; Korobka then removes symbolic links that lead outside. Existing files are never overwritten.

**Downloaded stays downloaded.** macOS marks files from the Internet so that Gatekeeper checks apps and scripts before they run. Korobka copies the mark from the archive to everything unpacked from it.

**Passwords stay off the command line.** Any process can read another's arguments, so 7-Zip and rar receive the password through standard input. Korobka does not store passwords. A copied password is marked as concealed, and clipboard managers that follow the convention do not keep it.

**Protection is tested, not assumed.** After creating an archive with a password, Korobka opens it without one. If that succeeds, or if there is not a single file to encrypt, the archive is not saved.

**No shell.** Tools are started by absolute path with a list of arguments. File names are taken literally and never treated as patterns or options.

**Parsing in a separate process.** Archives are parsed by 7-Zip outside the app. The one exception is the ZIP table of contents, which Korobka reads in Swift with every offset checked; tests feed it truncated and corrupted files.

**RAR encryption.** Korobka writes RAR 5.0 itself and uses Apple's CommonCrypto: AES-256 in CBC mode, a key made by PBKDF2 with HMAC-SHA256 and 32768 rounds, a random salt per archive and a random initialization vector per file and header.

**The Finder menu has almost no rights.** It runs in a sandboxed extension that cannot read your files. It leaves the chosen command in one private folder and opens a link to it. Such a link does nothing without the command, so a web page cannot make Korobka do anything.

**Pinned engine.** 7-Zip is built from its official source at a fixed commit with one [small patch](Vendor/7zip). There are no package-manager dependencies. GitHub Actions are pinned to commit SHAs. Releases carry a SHA-256 checksum and a build provenance attestation.

**No network.** Korobka makes no network requests.

## What to know about ZIP passwords

- *Strong* encryption is AES-256. Its strength is the strength of your password.
- *Simple* encryption is the original ZIP cipher, the only one Explorer supports. It is broken: with a known file inside, the contents can be recovered without the password. Use it against curiosity, not against an attacker.
- ZIP never hides file names. 7Z and RAR archives made by Korobka always do.

## Known limitations

- Releases are signed ad hoc and are not notarized by Apple. Verify the attestation or build from source.
- Korobka is not sandboxed: it saves results next to the original files.
