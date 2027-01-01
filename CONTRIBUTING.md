# Contributing

You need Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
make engine     # compiles 7-Zip, once
make project
open Korobka.xcodeproj
```

The Xcode project is generated from `project.yml` and is not in the repository.

## Layout

- `Packages/KorobkaKit/Sources/KorobkaCore` has no side effects: names, encodings, archive formats, command lines and the parsing of their output.
- `Packages/KorobkaKit/Sources/KorobkaEngine` works with files and processes.
- `App` is the interface, `Finder` is the extension with the context menu.
- `docs` is the [website](https://romabmstu.github.io/korobka/), published as is.

## Releases

Describe the changes in `CHANGELOG.md`, set the version in `Config/Base.xcconfig`, commit, and push a tag like `v0.1.2`. GitHub builds, signs and publishes the release, and installed copies find it within an hour.

The keys for that are made once by `scripts/create-signing-keys.sh`. Apps that are already installed accept updates only from the same keys.

## Pull requests

Run `make test` and `make format` first. New logic belongs in `KorobkaKit` and needs a test. Texts go to `App/Resources/Localizable.xcstrings` in English and Russian. If a change touches unpacking, passwords or processes, read [SECURITY.md](SECURITY.md).
