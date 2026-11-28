# Maintenance guide for PS Map + GPS

This file is the handoff for future maintainers and coding tools. Read README.md and VALIDATION.md first. Use neutral project language in documentation and preserve upstream credits. This package is a standalone map/GPS companion, not a character setup bundle.

## Supported baseline

- WoW Forever, Interface 16001.
- Official Polestar release tag `v0.4.3.1`, plus the documented navigation patch.
- Addon folder and namespace: `Polestar_Planner`, `PolestarPlanner`.
- SavedVariables: `PolestarPlannerDB`, generated on the receiving machine. Never bundle it.
- Share version: `0.1.10-share.1`.

Source checkouts contain `package/AddOns/Polestar_Planner/`. Release ZIPs place `AddOns/Polestar_Planner/` at their top level. Do not rename the addon: media paths and optional integrations refer to that folder.

## Architecture

| File / area | Responsibility |
| --- | --- |
| Bootstrap.lua | Companion lifecycle, settings and internal events; no guide progression |
| Adapter.lua | Defensive read access to Polestar; version metadata |
| UI/GPS.lua | Search, services, secure target button, persistent trip, final ETA, audio, arrival cleanup |
| UI/LiveMiniMap.lua | Compact shell, toolbar, follow/zoom, fading, settings, map visibility |
| UI/LiveMap.lua | Coordinates, map layers, route drawing, player/party markers |
| UI/LiveOpenMap.lua, OpenMap/ | Detailed terrain and world projection |
| UI/NativeTracking.lua | Borrowed native minimap, full-square projection, input restoration, tracking activation |
| UI/NativeHUD.lua | Original HUD suppression/restoration and addon-button tray |
| UI/TrackingRings.lua | Thin rings in map coordinates, clipping and distance labels |
| UI/TrackingQuestPins.lua | Best-effort native quest filter management/restoration |
| UI/LiveQuestie.lua | Companion quest pins, incremental scans and class filtering |
| UI/Glass.lua, Theme/ | Frame styling and shared widgets |
| Maps/RouteStrokes.lua | Route strokes and motion |
| Commands.lua, Bindings.xml | Public commands and optional bindings; no automatic key writes |

The GPS also uses Polestar navigation/search APIs directly; Adapter.lua is not the only integration boundary. Polestar owns routing, guides, transit data and the navigation arrow. The companion must not fake route completion by hiding only its own UI.

## Required GPS compatibility patch

The official `Polestar/Nav/Nav.lua` clears manual overrides when guide steps move. A standalone GPS trip carries `plannerGPS=true`; the patch returns early in `stepMoved()` for that override only:

```lua
if override and override.plannerGPS then return end
```

This preserves a selected destination through guide changes, including during a flight. Ordinary manual waypoints must retain their upstream behavior. Stop, explicit replacement, service arrival and dungeon-entry arrival still release the GPS trip.

Official file SHA-256:
`765e6b1581186ce1f15d067952a9ce536a077d36be80a0c03caed7aeef2ad742`

Patched file SHA-256:
`037ba4b34ac7c60a451d4080277fec230a91d0b4f172dd4e36cd3bd9bcd9c10c`

The full patched GPL source is included under `compatibility/Polestar-0.4.3.1/`. Do not install it over unknown core changes. Do not replace this guard with a blind event-driven target reset: that can cause route flicker, lost arrival state and repeated voice cues.

## Geometry and behavior that must survive changes

1. **One visible map.** No radar inset, no automatic reappearance of the corner minimap. The explicit “Show original minimap” opt-out is intentional.
2. Native tracking dots are rendered by the client; Lua is not enumerating enemy positions. Never manufacture unseen dots or promise increased detection range.
3. The native widget must remain a **square at its full projected size**. Trimming its width/height to the viewport squashes dots and shifts their positions. Do not clamp its center independently of the world transform.
4. A native frame extending past screen/viewport bounds may distort despite ordinary clipping. Preserve the full-square fit guard: cap tracking zoom and suspend native dots when the square cannot fit. Keep pan/zoom usable and retain the range rings and map.
5. The underlying projection radius comes from the client, typically about 233.33 yards outdoors here. **190 yards is only the green observed-visibility guide.** Never change the native projection scale to 190 to move the circle.
6. Keep thin orange 35-yard, yellow 100-yard and green approximately 190-yard rings, centered on the same projected position. No filled dark radar overlay. Off-screen arcs clip; never distort a circle to keep it inside the viewport.
7. Follow movement and radar alignment use the fast frame path. Expensive quest/data scans remain throttled. Updating position on a coarse 0.2-second refresh produces visible rubber-banding even when stationary alignment is correct.
8. Borrowed native frame parent, anchors, dimensions, mask, zoom, strata, input flags, scripts and filter state must be restored on opt-out/disable. Check split mouse-motion/click behavior. Native hover needs motion input while drag/clicks must reach PS map.
9. Retain the normal map route style outside tracking. During tracking use the current light-gray pulse, no dark outline/glow, rather than invisible alpha or a competing rainbow.
10. Terrain opacity must follow the map's fade state too. Keep the top-right auto-hide restore control reachable and settings menus open during interaction.

## Quest icons and tooltip limits

Some question marks and height chevrons come from the native renderer, even with QuestPOIs filtering off. Hiding all Questie frames is not a reliable fix for those symbols. Do not delete PS quest coverage merely to remove a duplicate native icon without an explicit design decision.

Anthion's class-specific turn-in variants have a narrow fallback when required class metadata is missing. Keep real quest-log turn-ins and authored guide steps authoritative. Do not apply guessed prerequisites globally or mark unrelated class variants available.

Native blip hover support is not confirmed on every game build. Automated mocks can prove flag restoration, not actual native hit testing. Report that distinction plainly.

## Updating for a new Polestar release

1. Obtain the official complete release, record its version/hash, and compare navigation APIs, target ownership, trip/arrival events, map-coordinate contracts and Codex search data.
2. Work on a staging copy. Never copy an entire installed addon or WTF tree into a distribution; it may contain personal helpers or snapshots.
3. Rebase the small `plannerGPS` guard onto the new core only after reviewing upstream changes. If upstream fixes continuity itself, remove the patch requirement and revise installers/tests together.
4. Update both installers' allowed version/core hashes and `compatibility/manifest.json`. Remove stale patch files. Refuse unknown core hashes.
5. Run the installer tests, Lua syntax checks and portable smoke scenarios. Then exercise a live test character with the checklist in VALIDATION.md.
6. Rebuild the archive from the explicit package payload and documentation. Scan all distributable text for local paths, character/account identifiers, macro contents and credentials. Preserve artwork/font/code notices.
7. Keep the older archive for rollback. Label a release as live-verified only after testing that exact build in game.

## Building and testing

`python3 tools/build_release.py` validates the payload manifest, collects documentation and portable tests, and writes `dist/PS-Map-GPS-Druid-0.1.10-share.1.zip` plus a SHA-256 file. It does not deploy to the game. Edit the build version when making a new release.

After changing payload files, deliberately regenerate `package/compatibility/manifest.json` checksums and review the diff. Never silently regenerate the manifest inside an installer to accept an unexpected file.

Run `python3 tests/test-install.py` for the Python installer fixture suite. For the Lua smoke test, extract the official complete release outside the source tree or under ignored `tests/vendor/`, then set `POLESTAR_STOCK_DIR` to its `Polestar` directory. `POLESTAR_CODEX_DIR` may override the sibling `Polestar_Codex` directory. Run `python3 tests/run-portable.py` with Lua 5.1 available. Generic stubs are included with their credits.

Windows PowerShell needs a real Windows run in addition to the Python suite. Check paths with spaces, fresh install, upgrade, already-patched core, deliberate version/hash mismatch and rollback refusal after edits.

## Privacy and release scope

Ship source, media, licenses, documentation, checksums and tests only. Exclude WTF, SavedVariables, screenshots with character data, cache, logs, account inventories, personal guides, equipment/macro/binding helpers, recovery records and installer backups. The private `Tools/` modules and the old Commands.lua character payload are deliberately absent. Do not restore them from an installed copy during an update.

The repository is public by the owner's explicit choice. Treat all committed files, history and release assets as public. Review releases for private data before publishing; do not invite collaborators or send messages to others without a separate instruction.
