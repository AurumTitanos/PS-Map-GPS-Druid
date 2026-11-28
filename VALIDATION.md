# Validation — 0.1.10-share.1

Recorded 2026-11-28, America/Chicago. This is a portable community preview. Packaging did not change the installed game.

## Completed

- Payload privacy audit: personal character helpers, private Commands.lua payload, account snapshots, macro tools and private guide packs excluded. All TOC/XML-loaded files and checked local media paths resolve. Both Ogg voice clips decode.
- Official Polestar 0.4.3.1 comparison: all 22 official addon/data folders were compared with the working installation. The only official file difference was the documented `Polestar/Nav/Nav.lua` GPS guard. No private core/data module is required by the package.
- Fresh-profile test using the actual package TOC/XML and official core/Codex data: map defaults, `/psmap`, `/psgps`, search, shared map/arrow target, guide-change GPS continuity, final ETA and stop passed.
- Isolated missing-core and missing-Codex scenarios passed without callback errors. Missing core is also blocked by the required dependency in WoW.
- Native radar mock checks passed for widest zoom, 190/100/35-yard guides, mouse flags and full minimap restoration on opt-out.
- The portable suite passed in both source-checkout and extracted-archive layouts. Package/test Lua syntax passed with Lua 5.1.
- Python installer fixture suite: **20 tests passed**, covering fresh and existing installations, already-patched core, reinstall, sequential rollback, version/hash checks, unsafe paths, post-install edits, backup corruption and simulated write failures. Unrelated-addon/account fixture sentinels remained unchanged.
- Package manifest hashes and archive CRC are checked by the release builder.

Detailed Lua outputs are in `tests/portable-results.txt` and `tests/portable-extracted-results.txt`. Installer coverage is in `tests/installer-test-results.json`.

## Still requires a live client / Windows

PowerShell 5.1 has been reviewed for parity but was not executed on Windows. The Python installer is executable-tested. No installer was run against the real game during this packaging task.

Mocks do not establish native renderer behavior, actual tracking detection distance, every interaction with another addon, audible playback or terrain alignment during real movement. The native-hover revision is specifically awaiting live confirmation.

Use this short acceptance check on the receiving installation:

1. Start a Druid with a fresh profile. Confirm PS map/GPS appear and the corner minimap is hidden. Open the addon-button tray.
2. Activate Track Humanoids. Confirm thin orange/yellow/green rings, correct facing arrow, enemy blips, readable gray route pulse and sensible cap on tracking zoom.
3. Move near a stationary player, zoom and pan near a zone edge. Confirm no squashed/off-screen blips; when the full-square guard pauses radar, recenter to restore it. Try hovering a tracked dot and record whether the game shows its name.
4. Search Light's Hope Chapel and Stratholme. Follow a route involving a flight; change/advance a guide mid-trip. Confirm the destination survives landing and arrival clears the route/target button once, with the voice cue if enabled.
5. Test repair/mail navigation, Stop, `/reload` during an active trip, map fading and the top-right auto-hide restore tab.
6. Turn tracking off, then use “Show original minimap.” Confirm the normal route style and original minimap controls restore correctly. Re-enable the PS map replacement if desired.

A remaining duplicate native quest marker is a documented limitation, not evidence of two independent tracking targets. Approximately 190 yards is a visibility reference, not a server-wide promise.
