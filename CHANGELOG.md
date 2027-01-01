# Changelog

## [0.1.1] - 2026-12-31

The first stable version.

Fixed since 0.1.0-beta.3:

- Dragging or unpacking a single file from a malicious archive could move one of your own files, if the name of the entry contained `..`.
- The app was signed with a debugging entitlement, which let other programs read its memory.
- Archives with relative links such as `bin/tool -> ../lib/tool.js` did not unpack, or the links were replaced with empty files.
- Read-only files from a downloaded archive did not get the quarantine mark.
- Links from a chosen folder to files outside of it were followed without a warning. They are now left out and listed.
- Margins were wrong in a window opened from the right-click menu.
