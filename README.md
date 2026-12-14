# Win32 Moderniser Exclusions

A curated list of applications and executables recommended to exclude from the **Win32 Moderniser** Windhawk mod, along with ready-to-paste exclusion lists.

## Excluded Applications

<!-- TABLE_START -->
| Application Name | Exe Name | Reason |
| --- | --- | --- |
| Directory Opus | `DOpus.exe` | TBD |
| Windhawk | `windhawk.exe` | TBD |
| Telegram | `Telegram.exe` | TBD |
| RetroBar | `RetroBar.exe` | TBD |
| SmartContextMenu | `SmartContextMenu.exe` | TBD |
| ShareX | `ShareX.exe` | TBD |
| SourceGit | `SourceGit.exe` | TBD |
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

## Process Exclusion List

Copy and paste into Windhawk's **Advanced → Process exclusion list**:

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
