# PS Map + GPS — Druid edition

A compact, lightly frosted map with destination search, Polestar navigation and live Track Humanoids radar. Built for **WoW Forever (Interface 16001)** and **Polestar 0.4.3.1**. This is a community preview, not an official Polestar release.

**It replaces the corner vanilla minimap with PS map by default.** The normal full-screen world map still works. Tracking uses the game's native minimap renderer underneath PS map to display the real tracking dots; it does not reveal hidden players or extend tracking range.

## Install

Download the **[ready-to-install ZIP](https://github.com/AurumTitanos/PS-Map-GPS-Druid/releases/download/v0.1.10-share.1/PS-Map-GPS-Druid-0.1.10-share.1.zip)** from the [release page](https://github.com/AurumTitanos/PS-Map-GPS-Druid/releases/tag/v0.1.10-share.1). The release includes a SHA-256 file. The repository and release downloads are public; no GitHub account is needed to download the ZIP.

1. Exit WoW completely.
2. Install the **complete [Polestar 0.4.3.1 release](https://github.com/fitzforge/polestar/releases/tag/v0.4.3.1)** into your game's `Interface/AddOns` folder. Keep all the supplied companion/data folders, including Codex and navigation data. Installing only the `Polestar` folder leaves search and travel data incomplete.
3. Extract this package somewhere outside `AddOns`.
4. **Windows:** open `Install.cmd`, then select your game's `Interface/AddOns` folder. **Linux/Wine:** run `python3 install.py '/path/to/_forever_/Interface/AddOns'`. Python 3.8+ is sufficient; no extra packages are needed.
5. Start WoW. Enable **Polestar** and **PS Map + GPS (Druid)** in the addon list. PS map and GPS open on a fresh profile. Use `/psmap` and `/psgps` to reopen them.

From a source checkout, the installer files are under `package/`. From a release ZIP they are at the top level. Keep the folder name **Polestar_Planner** unchanged; texture and sound paths depend on it.

### What the installer changes

It installs `Polestar_Planner` and applies **one compatibility patch to `Polestar/Nav/Nav.lua`**. That patch preserves standalone GPS destinations when guide steps change during travel. It is required for this version's GPS continuity.

The installer checks package hashes, the exact Polestar version and the original/already-patched navigation file before writing. Unknown core modifications or newer Polestar versions are rejected. Existing companion files and the navigation file are backed up under `Interface/PSMapGPS-Backups/<timestamp>/`, outside the addon directory. It does not import account settings, characters, macros, key bindings, bags or quests.

Windows uses built-in PowerShell 5.1. The launcher changes execution policy only for that process, not the machine. No administrator access or downloads are needed. The Python installer is the tested alternative on any system with Python available.

## Use it

| Control | Action |
| --- | --- |
| `/psmap` | Show or hide the compact map |
| `/psgps` or the compass button on PS map | Show or hide destination search |
| `/psplanner` | Open the larger Planner view |
| `/psplanner perf` | Show quest-pin refresh diagnostics |
| Drag terrain / mouse wheel | Pan / zoom |
| Drag an empty part of the toolbar; bottom-right resize grip | Move / resize PS map |
| Alt + left-drag anywhere on GPS | Move GPS |
| Player arrow button | Recenter on yourself |
| Cog button | Tracking, addon buttons, voice, opacity and visibility options |

Hover toolbar icons for their labels. Follow mode keeps the map near you. A new route briefly shows an overview, then returns to a closer view. Manual zoom takes precedence. The map can pan across zone boundaries.

### GPS

Type a place or NPC name, then choose a result. For example, search **Stratholme** or **light hope**. The five shortcuts find nearby **bank, repair, mailbox, vendor and auction house** locations. GPS uses the same Polestar arrow, route drawing and travel planning as PS map, without requiring an open guide. The time shown estimates travel to the **final destination**, including remaining legs.

Search is limited to Polestar's mapped data; arbitrary player names are not live search targets. Dungeon results lead to entrances, not turn-by-turn navigation through interiors. NPC availability and coordinates may differ by server phase. A nearby service is not guaranteed to exist in every version of the world.

For NPC destinations, the target button can target and star-mark the NPC on a click when the game permits it. Navigation does not move the character or automatically cast tracking. Stop with the X beside the route time. GPS clears its destination at arrival and can play “Navigating to your destination” / “You've arrived.” Toggle **GPS voice** in the map's cog menu.

### Druid tracking

Enable **Auto Track Humanoids overlay** in the cog menu, then activate Track Humanoids in game. The real tracking dots appear over PS map automatically. The native radar stays at its widest zoom.

- **Orange: 35 yards.** A distance reference, not a guarantee that a particular spell is usable.
- **Yellow: 100 yards.** A second distance reference.
- **Green: approximately 190 yards.** A guide based on observed player disappearance on Forever, not a universal detection guarantee. Stealth, visibility rules and server behavior still apply.

The native projection radius (roughly 233 yards outdoors in the observed client) is separate from the green visibility guide. Shrinking the green circle does not rescale the tracking dots.

While tracking, the route becomes a gently pulsing light-gray line/dots so enemies remain easier to see. Turning tracking off restores the selected route color. The game supplies the player-facing arrow in radar mode; the customizable PS arrow is used otherwise.

## Limits to know before installing

- **Tracking zoom is capped for correct alignment.** The native radar must remain a full, unsquashed square. If panning would clip that square, native dots pause until it fits again; the map remains free to pan. Use the Player button to recenter. There is no radar inset or automatic return to the vanilla minimap.
- **Some native quest symbols can duplicate PS/Questie pins while tracking.** Those native symbols cannot currently be hidden selectively without losing useful map information. PS quest pins remain enabled.
- **Hovering tracked dots is experimental.** Mouse input has been revised, but names on every native blip still need live confirmation. The packaged tests cannot prove the game's native tooltip behavior.
- This does not provide verified live positioning inside dungeons. Optional dungeon layouts are reference maps.
- The native minimap, tracking renderer and other minimap addons can compete for control. Avoid running another minimap replacement alongside this one. Questie is optional; standalone OpenMap is not required because the renderer is embedded.
- Compatibility is pinned to Polestar **0.4.3.1**. Updating Polestar can overwrite the GPS patch. Do not force this patch onto a different release; see [AI_GUIDE.md](AI_GUIDE.md).

## Restore / uninstall

For a visual opt-out, choose **Show original minimap** in the cog menu. This disables the PS tracking overlay and restores the corner minimap. To remove the companion, disable **PS Map + GPS (Druid)** at character selection and restart the client.

To restore the files from an installer backup, exit WoW and run one of:

```powershell
.\Install.cmd -Rollback 'C:\Games\World of Warcraft\_forever_\Interface\PSMapGPS-Backups\BACKUP'
```

```sh
python3 install.py --rollback '/path/to/Interface/PSMapGPS-Backups/BACKUP'
```

Use the backup path printed by the installer. Rollback refuses to overwrite files changed since installation. Roll back the newest installation first. Account settings are retained. A clean reinstall of official Polestar also restores its original navigation file.

## Checks, credits and maintenance

The package includes source, a hash manifest, installer tests and a fresh-profile Lua smoke test. [VALIDATION.md](VALIDATION.md) records what was checked and what still needs a live client. Windows PowerShell has been reviewed but has not been executed on Windows for this release.

[AI_GUIDE.md](AI_GUIDE.md) describes the architecture, update procedure and regressions to avoid. This is the map/GPS/radar package; it does not include personal gearing guides, farming tools, gear-set macros or saved character data.

Companion code is GPL-3.0-only, with retained upstream notices. Embedded OpenMap code is MIT; Blizzard game artwork, font and audio notices are separate. See [NOTICE.txt](package/AddOns/Polestar_Planner/NOTICE.txt) and the licenses beside each component. In a source checkout, those files are under `package/AddOns/Polestar_Planner/`.
