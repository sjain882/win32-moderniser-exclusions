# Win32 Moderniser Exclusions

A curated list of applications and executables recommended to exclude from the **Win32 Moderniser** Windhawk mod, along with ready-to-paste exclusion lists.

## Excluded Applications

<!-- TABLE_START -->
| Application Name | Exe Name | Reason | Last Checked | Last Tested on Mod Version |
| --- | --- | --- | --- | --- |
| Directory Opus | `DOpus.exe` | Conflicts with DOpus' own proprietary styling that it applies to explorer based subprocesses | 2026-12-14 | 1.0.5.1 |
| Windhawk | `windhawk.exe` | TBD | TBD | TBD |
| Telegram | `Telegram.exe` | TBD | TBD | TBD |
| RetroBar | `RetroBar.exe` | TBD | TBD | TBD |
| SmartContextMenu | `SmartContextMenu.exe` | TBD | TBD | TBD |
| ShareX | `ShareX.exe` | TBD | TBD | TBD |
| SourceGit | `SourceGit.exe` | TBD | TBD | TBD |
<!-- TABLE_END -->

---

## Dark Mode Exclude List

Copy and paste into the mod's YAML settings:

<!-- DARK_MODE_LIST_START -->
```yaml
DarkModeExcludeList:
  - target: DOpus.exe
  - target: windhawk.exe
  - target: Telegram.exe
  - target: RetroBar.exe
  - target: ShareX.exe
  - target: SourceGit.exe
```
<!-- DARK_MODE_LIST_END -->

---

## Custom Process Exclusion List

Copy and paste into Win32 Moderniser's **Mod Settings → Advanced → Custom process exclusion list**:

<!-- PROCESS_LIST_START -->
```text
DOpus.exe
windhawk.exe
Telegram.exe
RetroBar.exe
SmartContextMenu.exe
ShareX.exe
SourceGit.exe
```
<!-- PROCESS_LIST_END -->

---

## Past Conflicts (Now Resolved)

Applications that previously conflicted with Win32 Moderniser and have since been resolved:

<!-- RESOLVED_TABLE_START -->
| Application Name | Exe Name | Reason |
| --- | --- | --- |
<!-- RESOLVED_TABLE_END -->
