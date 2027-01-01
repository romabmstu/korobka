# Changelog

## [0.1.2] - 2027-01-01

- Korobka updates itself. It downloads a new version in the background and installs it when you quit, or at once if you click Restart Now. Can be turned off in Settings.
- Releases are signed with the same certificate, so macOS no longer asks for access to folders after every update. It asks one last time after this one.
- Quitting while an archive was being made left the app running without windows.

Versions 0.1.1 and older cannot update themselves: download this one and replace the old copy.

## [0.1.1] - 2026-12-31

The first stable version.

Fixed since 0.1.0-beta.3:

- Dragging or unpacking a single file from a malicious archive could move one of your own files, if the name of the entry contained `..`.
- The app was signed with a debugging entitlement, which let other programs read its memory.
- Archives with relative links such as `bin/tool -> ../lib/tool.js` did not unpack, or the links were replaced with empty files.
- Read-only files from a downloaded archive did not get the quarantine mark.
- Links from a chosen folder to files outside of it were followed without a warning. They are now left out and listed.
- Margins were wrong in a window opened from the right-click menu.
