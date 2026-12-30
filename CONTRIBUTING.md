# Contributing

You need Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
make engine    # builds 7-Zip from source, takes a few minutes the first time
make project
open Korobka.xcodeproj
```

`Korobka.xcodeproj` is generated from `project.yml` and is not checked in. Change `project.yml`, not the project file.

## Where things are

- `Packages/KorobkaKit/Sources/KorobkaCore`: rules without side effects, such as Windows file names, encodings and command lines.
- `Packages/KorobkaKit/Sources/KorobkaEngine`: files, processes, packing and unpacking.
- `App`: windows and views. Keep it thin.

## Before opening a pull request

- `make test` passes. New logic goes into `KorobkaKit` with tests.
- `make format` has been run.
- User-facing strings are in `App/Resources/Localizable.xcstrings` in English and Russian.
- Anything that runs a process or touches files from an archive follows [SECURITY.md](SECURITY.md).

Keep pull requests focused: one change, one reason.
