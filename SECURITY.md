# Security

## Reporting a vulnerability

Please use [private vulnerability reporting](https://github.com/romabmstu/korobka/security/advisories/new), not a public issue. Only the latest release is supported.

## Unpacking

An archive from the Internet is untrusted input.

7-Zip parses it in a separate process and unpacks it to a new folder with mode 0700 next to the destination. The result is then moved into place with `RENAME_EXCL`, so an existing file is never replaced.

Before that, `UnpackedTree` goes through everything that was unpacked and does not rely on the checks in 7-Zip:

- symbolic links are resolved one component at a time, the way the kernel does it, and removed if any step leaves the unpacked folder;
- setuid, setgid and sticky bits are cleared, devices and pipes are deleted;
- `com.apple.quarantine` is copied from the archive to every file and folder, so Gatekeeper still checks what was inside. The "approved by user" flag is not copied. If the attribute cannot be set, unpacking fails.

`..` in the names of entries is dropped, both by 7-Zip and when a single file is looked up.

The only parser in the app itself is `ZipReport`, which reads the central directory of ZIP files. Every offset is checked, and the tests feed it truncated and corrupted input.

## Packing

A symbolic link inside a chosen folder is followed only if its target is in the same folder. Otherwise a link planted in a project from someone else could add a private file to the archive.

Tools are started by absolute path, without a shell. File names follow `--` and are not treated as patterns.

## Passwords

They go to `7zz` and `rar` through standard input, because arguments are visible to every process. They are not saved. A copied password is marked with `org.nspasteboard.ConcealedType`.

After an archive has been created with a password, Korobka tries to open it without one and deletes it if that succeeds.

RAR archives use AES-256-CBC from CommonCrypto with a key derived by PBKDF2-HMAC-SHA256 (32,768 iterations), a random salt per archive and a random IV per file and header.

ZipCrypto is broken: with a known file inside, the contents can be recovered without the password. It is offered because Explorer supports no other encryption.

## The Finder extension

It is sandboxed and can write only to `~/Library/Application Support/io.github.romabmstu.Korobka`. It saves the chosen command there and opens a `korobka:` link with a random ID. A link without a saved command does nothing, so a web page cannot use the scheme.

## Updates

Once an hour while it is open, Korobka requests `update.json` from the latest release on GitHub, without cookies or identifiers. This can be turned off in Settings.

`update.json` holds the version, build number, size and SHA-256 of `Korobka.zip` and an Ed25519 signature over those exact bytes. The public key is in `App/Info.plist`. Before anything is replaced:

- the signature must be valid and the build number greater than the current one, so an old release cannot be passed off as new;
- the archive must have the signed size and hash;
- the unpacked app must have a valid code signature with the same bundle identifier and the same certificate as the running one.

The app is swapped in one step when it quits. If that fails, the old version stays.

## Builds

Releases are built by GitHub Actions with the Hardened Runtime and without `get-task-allow`. Actions are pinned to commits, 7-Zip to a commit of its official repository plus one [patch](Vendor/7zip). There are no package dependencies. Every release has a SHA-256 checksum and a build provenance attestation. The signing keys are in the secrets of the repository and are available only to the release workflow.

## Known limitations

- Releases are signed with a self-signed certificate and not notarized.
- The app itself is not sandboxed, because it saves results next to the originals.
- The size of unpacked data is not limited. An archive bomb fills the disk until unpacking fails, and the partial result is then deleted.
