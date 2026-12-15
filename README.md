# Win32 Moderniser Exclusions

A curated list of applications and executables recommended to exclude from the **Win32 Moderniser** Windhawk mod, along with ready-to-paste exclusion lists.

## Excluded Applications

<!-- TABLE_START -->
| Application Name | Exe Name | Reason | Last Checked | Last Tested on Mod Version |
| --- | --- | --- | --- | --- |
| Directory Opus | `DOpus.exe` | Conflicts with DOpus' own proprietary styling that it applies to explorer based subprocesses, and over time, mods that override accent colours (such as custom title bar mods, this mod, Accent Highlight Color) can cause DOpus's light theme titlebar colour to become glitched into a solid fill of the system's accent colour, which looks wrong and is broken. Fixing it is not possible without manually restoring a backup or editing the theme files manually (quite difficult). It seems to bake itself into DOpus even after all mods / windhawk is disabled and is very hard to remove, usually happens after a few weeks. Additionally, a black colour may get applied to the titlebar and tab bar background in light mode permanently. Also, weird black bars between item groups on top-bar context dropdown menus | 2026-12-14 | 1.0.5.1 |
| Windhawk | `windhawk.exe` | TBD | TBD | TBD |
| SmartContextMenu | `SmartContextMenu.exe` | Broken settings window in dark theme (white areas everywhere) | 2026-12-14 | 1.0.5.1 |
| ShareX | `ShareX.exe` | In ShareX 21 (legacy WinForms version) the image editor's text boxes gets silently inverted in colour, which only shows up on image save, causing data loss. This can be resolved by either excluding it from this mod, or upgrading ShareX to its new vibecoded slop UI. Unfortunately, the image editor in ShareX 21 does not load under a separate .exe name so all of ShareX must be excluded. | 2026-12-14 | 1.0.5.1 |
| SourceGit | `SourceGit.exe` | Heavy cursor lag when launching the program for 3-4s, unconfirmed if related to this mod, investigating | 2026-12-14 | 1.0.5.1 |
| Visual Studio 2019/2022/2026+ | `devenv.exe` | Various broken dialogs, such as Options and Import/Export settings | 2026-12-14 | 1.0.5.1 |
| Quick Share by Google (not the Samsung edition, formerly Nearby Share) | `nearby_share.exe` | Instant CTD on launch | 2026-12-15 | 1.0.5.1 |
<!-- TABLE_END -->

---

## Dark Mode Exclude List

Copy and paste into the mod's YAML settings:

<!-- DARK_MODE_LIST_START -->
```yaml
DarkModeExcludeList:
  - target: DOpus.exe
  - target: windhawk.exe
  - target: ShareX.exe
  - target: SourceGit.exe
  - target: SmartContextMenu.exe
  - target: devenv.exe
  - target: nearby_share.exe
```
<!-- DARK_MODE_LIST_END -->

---

## Custom Process Exclusion List

Copy and paste into Win32 Moderniser's **Mod Settings → Advanced → Custom process exclusion list**:

<!-- PROCESS_LIST_START -->
```text
DOpus.exe
windhawk.exe
SmartContextMenu.exe
ShareX.exe
SourceGit.exe
devenv.exe
nearby_share.exe
```
<!-- PROCESS_LIST_END -->

---

## Minor Notes

Informational notes on minor quirks or observations — these applications do **not** need to be excluded:

<!-- MINOR_TABLE_START -->
| Application Name | Exe Name | Notes | Last Checked | Last Tested on Mod Version |
| --- | --- | --- | --- | --- |
| Autoruns | `Autoruns64.exe` | Select Options > Themes > Dark manually - Light and/or Use System Setting won't work properly. | 2026-12-14 | 1.0.5.1 |
<!-- MINOR_TABLE_END -->

---

## Past Issues (Now Resolved)

Applications that previously had issues with Win32 Moderniser and have since been resolved:

<!-- RESOLVED_TABLE_START -->
| Application Name | Exe Name | Reason |
| --- | --- | --- |
| RetroBar | `RetroBar.exe` | Right click context menu on the taskbar showed white on white text in dark theme. Unreadable properties window |
| Telegram | `Telegram.exe` | Invisible text in dark mode |
<!-- RESOLVED_TABLE_END -->
