# 7-Zip

Korobka runs [7-Zip](https://github.com/ip7z/7zip) by Igor Pavlov as a separate program inside the app bundle. `scripts/build-engine.sh` builds it from the official source, pinned to the commit of a release.

`code-pages.patch` is the only change. On macOS the original reads every name in an old ZIP archive as UTF-8, so Russian names packed on Windows turn into gibberish. The patch makes the `-mcp` switch convert them from the given code page with the system's `iconv`.

7-Zip is licensed under the GNU LGPL 2.1 or later. Its RAR code carries the unRAR restriction: it may not be used to create a RAR-compatible archiver. The texts are in [licenses](licenses) and ship inside the app.

To move to a newer release, change `version` and `commit` in the script and run `make test`.
