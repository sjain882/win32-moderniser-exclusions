#!/usr/bin/env python3
"""Interactive helper to remove an exclusion from README.md after exact-matching all 5 columns, optionally archive it to Past Conflicts (Now Resolved), and push."""

from __future__ import annotations

import argparse
from datetime import date
import re
import subprocess
import sys
from pathlib import Path

REPO_DIR = Path(__file__).resolve().parent
README_PATH = REPO_DIR / "README.md"

TABLE_START = "<!-- TABLE_START -->"
TABLE_END = "<!-- TABLE_END -->"
DARK_START = "<!-- DARK_MODE_LIST_START -->"
DARK_END = "<!-- DARK_MODE_LIST_END -->"
PROC_START = "<!-- PROCESS_LIST_START -->"
PROC_END = "<!-- PROCESS_LIST_END -->"
RESOLVED_START = "<!-- RESOLVED_TABLE_START -->"
RESOLVED_END = "<!-- RESOLVED_TABLE_END -->"


def prompt_required(label: str) -> str:
    while True:
        try:
            value = input(f"{label}: ").strip()
        except EOFError:
            print("\nAborted.", file=sys.stderr)
            sys.exit(1)
        if value:
            return value
        print("Value is required and cannot be empty. Please try again.")


def prompt_with_default(label: str, default_value: str) -> str:
    try:
        value = input(f"{label} (default: {default_value}): ").strip()
    except EOFError:
        print("\nAborted.", file=sys.stderr)
        sys.exit(1)
    return value if value else default_value


def escape_markdown_cell(text: str) -> str:
    clean = re.sub(r"[\r\n]+", " ", text).strip()
    return clean.replace("|", r"\|")


def normalize_yes_no(choice: str) -> bool | None:
    mapping = {
        "": True,
        "y": True,
        "yes": True,
        "n": False,
        "no": False,
    }
    return mapping.get(choice.strip().lower())


def extract_block(content: str, start_marker: str, end_marker: str) -> str:
    pattern = re.compile(
        re.escape(start_marker) + r"\n(.*?)\n" + re.escape(end_marker),
        re.DOTALL,
    )
    match = pattern.search(content)
    if not match:
        raise ValueError(f"Could not find markers {start_marker!r} ... {end_marker!r} in README.md")
    return match.group(1)


def update_block(content: str, start_marker: str, end_marker: str, new_inner: str) -> str:
    pattern = re.compile(
        r"(" + re.escape(start_marker) + r"\n)(.*?)(\n" + re.escape(end_marker) + r")",
        re.DOTALL,
    )
    if not pattern.search(content):
        raise ValueError(f"Could not find markers {start_marker!r} ... {end_marker!r} in README.md")
    return pattern.sub(lambda m: m.group(1) + new_inner + m.group(3), content, count=1)


def parse_markdown_row(row: str) -> dict[str, str] | None:
    trimmed = row.strip()
    if not trimmed.startswith("|") or not trimmed.endswith("|"):
        return None
    inner = trimmed[1:-1]
    parts = re.split(r"(?<!\\)\|", inner)
    if len(parts) != 5:
        return None
    cells = [part.strip().replace(r"\|", "|") for part in parts]
    exe_cell = cells[1]
    if exe_cell.startswith("`") and exe_cell.endswith("`") and len(exe_cell) >= 2:
        exe_cell = exe_cell[1:-1].strip()
    return {
        "app_name": cells[0],
        "exe_name": exe_cell,
        "reason": cells[2],
        "last_checked": cells[3],
        "mod_version": cells[4],
    }


def run_git(*args: str, capture: bool = False) -> subprocess.CompletedProcess[str]:
    result = subprocess.run(
        ["git", "-C", str(REPO_DIR), *args],
        text=True,
        capture_output=capture,
        check=False,
    )
    if result.returncode != 0:
        detail = result.stderr.strip() if capture and result.stderr else f"exit code {result.returncode}"
        raise RuntimeError(f"git {' '.join(args)} failed: {detail}")
    return result


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Remove an exclusion entry from README.md (requires all 5 column values to match), commit, and push."
    )
    parser.add_argument("--app", dest="app_name", help="Exact Application name")
    parser.add_argument("--exe", dest="exe_name", help="Exact Executable name (e.g. App.exe)")
    parser.add_argument("--reason", help="Exact Reason")
    parser.add_argument("--last-checked", dest="last_checked", help="Exact Last checked value (default: today YYYY-MM-DD)")
    parser.add_argument("--mod-version", dest="mod_version", help="Exact Last tested on mod version value")
    parser.add_argument(
        "--archive",
        choices=["yes", "no", "y", "n"],
        help="Move entry to 'Past Conflicts (Now Resolved)' (default: prompt)",
    )
    parser.add_argument("--no-commit", action="store_true", help="Update README.md only; skip git commit & push")
    parser.add_argument("--no-push", action="store_true", help="Commit changes locally; skip git push")
    return parser.parse_args()


def main() -> int:
    if not README_PATH.is_file():
        print(f"Error: README.md not found at {README_PATH}", file=sys.stderr)
        return 1

    args = parse_args()

    # 1. Require all 5 values (Last checked defaults to today)
    app_name = args.app_name.strip() if args.app_name and args.app_name.strip() else prompt_required("Application name")
    exe_name = (
        args.exe_name.strip()
        if args.exe_name and args.exe_name.strip()
        else prompt_required("Exe name (e.g. App.exe)")
    )
    reason = args.reason.strip() if args.reason and args.reason.strip() else prompt_required("Reason")

    today = date.today().isoformat()
    last_checked = (
        args.last_checked.strip()
        if args.last_checked and args.last_checked.strip()
        else prompt_with_default("Last checked", today)
    )
    mod_version = (
        args.mod_version.strip()
        if args.mod_version and args.mod_version.strip()
        else prompt_required("Last tested on mod version")
    )

    # 2. Read README.md and normalize to LF
    content = README_PATH.read_text(encoding="utf-8").replace("\r\n", "\n")

    # 3. Verify an exact match across all 5 table columns
    table_block = extract_block(content, TABLE_START, TABLE_END)
    table_lines = [line for line in table_block.split("\n") if line.strip()]

    match_idx = -1
    near_match_mismatches: list[str] | None = None

    for idx in range(2, len(table_lines)):
        parsed = parse_markdown_row(table_lines[idx])
        if parsed is None:
            continue

        mismatches: list[str] = []
        if parsed["app_name"] != app_name:
            mismatches.append("Application name")
        if parsed["exe_name"] != exe_name:
            mismatches.append("Exe name")
        if parsed["reason"] != reason:
            mismatches.append("Reason")
        if parsed["last_checked"] != last_checked:
            mismatches.append("Last checked")
        if parsed["mod_version"] != mod_version:
            mismatches.append("Last tested on mod version")

        if not mismatches:
            match_idx = idx
            break

        if parsed["exe_name"].lower() == exe_name.lower():
            near_match_mismatches = mismatches

    if match_idx < 0:
        print("\nRemoval aborted: no table row matched all 5 values exactly.", file=sys.stderr)
        if near_match_mismatches is not None:
            print(
                f"A row for '{exe_name}' exists, but these field(s) did not match: {', '.join(near_match_mismatches)}",
                file=sys.stderr,
            )
        return 1

    # Ask whether to move the removed entry into Past Conflicts (Now Resolved)
    move_to_resolved: bool | None = None
    if args.archive is not None:
        move_to_resolved = normalize_yes_no(args.archive)
    else:
        while move_to_resolved is None:
            try:
                raw_choice = input("Move to 'Past Conflicts (Now Resolved)'? [Y/n] (default: Y): ")
            except EOFError:
                print("\nAborted.", file=sys.stderr)
                return 1
            move_to_resolved = normalize_yes_no(raw_choice)
            if move_to_resolved is None:
                print("Please enter Y or N (or press Enter for Yes).")

    # Remove matched table row
    del table_lines[match_idx]
    content = update_block(content, TABLE_START, TABLE_END, "\n".join(table_lines))

    # 4. Remove from DarkModeExcludeList if present
    dark_block = extract_block(content, DARK_START, DARK_END)
    target_pattern = re.compile(r"^\s*-\s*target:\s*(.+?)\s*$")
    new_dark_lines: list[str] = []
    removed_from_dark = False
    for line in dark_block.split("\n"):
        match = target_pattern.match(line)
        if match and match.group(1).strip().lower() == exe_name.lower():
            removed_from_dark = True
            continue
        new_dark_lines.append(line)
    if removed_from_dark:
        content = update_block(content, DARK_START, DARK_END, "\n".join(new_dark_lines))

    # 5. Remove from Custom Process Exclusion List if present
    proc_block = extract_block(content, PROC_START, PROC_END)
    new_proc_lines: list[str] = []
    removed_from_proc = False
    for line in proc_block.split("\n"):
        trimmed = line.strip()
        if not trimmed.startswith("```") and trimmed.lower() == exe_name.lower():
            removed_from_proc = True
            continue
        new_proc_lines.append(line)
    if removed_from_proc:
        content = update_block(content, PROC_START, PROC_END, "\n".join(new_proc_lines))

    # 6. Optionally add to Past Conflicts (Now Resolved)
    if move_to_resolved:
        resolved_block = extract_block(content, RESOLVED_START, RESOLVED_END)
        resolved_lines = [line for line in resolved_block.split("\n") if line.strip()]

        safe_app = escape_markdown_cell(app_name)
        safe_exe = escape_markdown_cell(exe_name)
        safe_reason = escape_markdown_cell(reason)
        resolved_row = f"| {safe_app} | `{safe_exe}` | {safe_reason} |"

        updated_resolved = False
        row_pattern = re.compile(r"^\|\s*(?:\\.|[^|])*?\s*\|\s*`?([^`|]+?)`?\s*\|")
        for idx in range(2, len(resolved_lines)):
            match = row_pattern.match(resolved_lines[idx])
            if match and match.group(1).strip().lower() == exe_name.lower():
                resolved_lines[idx] = resolved_row
                updated_resolved = True
                break

        if not updated_resolved:
            resolved_lines.append(resolved_row)

        content = update_block(content, RESOLVED_START, RESOLVED_END, "\n".join(resolved_lines))

    # 7. Write updated README.md (UTF-8, LF)
    with README_PATH.open("w", encoding="utf-8", newline="\n") as handle:
        handle.write(content)

    removed_sections = ["table"]
    if removed_from_dark:
        removed_sections.append("DarkModeExcludeList")
    if removed_from_proc:
        removed_sections.append("Custom Process Exclusion List")

    if move_to_resolved:
        print(
            f"\nRemoved '{app_name}' ({exe_name}) from: {', '.join(removed_sections)}, "
            "and moved to Past Conflicts (Now Resolved)."
        )
    else:
        print(f"\nRemoved '{app_name}' ({exe_name}) from: {', '.join(removed_sections)}.")

    if args.no_commit:
        print("Skipping git commit and push (--no-commit).")
        return 0

    # 8. Commit and push automatically
    status = run_git("status", "--porcelain", "--", "README.md", capture=True)
    if not status.stdout.strip():
        print("No changes to README.md; skipping commit and push.")
        return 0

    commit_msg = (
        f"Mark {app_name} ({exe_name}) as resolved"
        if move_to_resolved
        else f"Remove {app_name} ({exe_name}) from exclusions"
    )

    run_git("add", "--", "README.md")
    run_git("commit", "-m", commit_msg)

    if args.no_push:
        print("Committed changes. Skipping push (--no-push).")
        return 0

    print("Pushing to remote...")
    run_git("push")
    print("Done! README.md updated and pushed.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        print("\nAborted.", file=sys.stderr)
        sys.exit(130)
    except Exception as exc:
        print(f"Error: {exc}", file=sys.stderr)
        sys.exit(1)
