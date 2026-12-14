#!/usr/bin/env python3
"""Interactive helper to add/update an informational entry in the Minor Notes table in README.md and push."""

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
MINOR_START = "<!-- MINOR_TABLE_START -->"
MINOR_END = "<!-- MINOR_TABLE_END -->"


def prompt_required(label: str) -> str:
    while True:
        try:
            value = input(f"{label}: ").strip()
        except EOFError:
            print("\nAborted.", file=sys.stderr)
            sys.exit(1)
        if value:
            return value
        print("Value cannot be empty. Please try again.")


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


def latest_mod_version(lines: list[str]) -> str | None:
    last_col_pattern = re.compile(r"\|\s*([^|]+?)\s*\|$")
    for line in reversed(lines[2:]):
        match = last_col_pattern.search(line)
        if match:
            ver = match.group(1).strip()
            if ver and ver.lower() != "tbd":
                return ver
    return None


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
        description="Add or update a Minor Notes entry in README.md (informational only; not excluded), commit, and push."
    )
    parser.add_argument("--app", dest="app_name", help="Application name")
    parser.add_argument("--exe", dest="exe_name", help="Executable name (e.g. App.exe)")
    parser.add_argument("--notes", help="Informational note")
    parser.add_argument("--last-checked", dest="last_checked", help="Date last checked (default: today YYYY-MM-DD)")
    parser.add_argument("--mod-version", dest="mod_version", help="Last tested on mod version")
    parser.add_argument("--no-commit", action="store_true", help="Update README.md only; skip git commit & push")
    parser.add_argument("--no-push", action="store_true", help="Commit changes locally; skip git push")
    return parser.parse_args()


def main() -> int:
    if not README_PATH.is_file():
        print(f"Error: README.md not found at {README_PATH}", file=sys.stderr)
        return 1

    args = parse_args()

    # 1. Read README.md first so we can infer the latest mod version as a default
    content = README_PATH.read_text(encoding="utf-8").replace("\r\n", "\n")

    minor_block = extract_block(content, MINOR_START, MINOR_END)
    minor_lines = [line for line in minor_block.split("\n") if line.strip()]

    default_mod_version = latest_mod_version(minor_lines)
    if not default_mod_version:
        main_block = extract_block(content, TABLE_START, TABLE_END)
        main_lines = [line for line in main_block.split("\n") if line.strip()]
        default_mod_version = latest_mod_version(main_lines)
    if not default_mod_version:
        default_mod_version = "TBD"

    # 2. Gather inputs in order: app name, exe name, notes, last checked, mod version
    app_name = args.app_name.strip() if args.app_name and args.app_name.strip() else prompt_required("Application name")
    exe_name = (
        args.exe_name.strip()
        if args.exe_name and args.exe_name.strip()
        else prompt_required("Exe name (e.g. App.exe)")
    )
    notes = args.notes.strip() if args.notes and args.notes.strip() else prompt_required("Notes")

    today = date.today().isoformat()
    last_checked = (
        args.last_checked.strip()
        if args.last_checked and args.last_checked.strip()
        else prompt_with_default("Last checked", today)
    )
    mod_version = (
        args.mod_version.strip()
        if args.mod_version and args.mod_version.strip()
        else prompt_with_default("Last tested on mod version", default_mod_version)
    )

    # 3. Update Minor Notes table only (do not add to exclusion lists)
    safe_app = escape_markdown_cell(app_name)
    safe_exe = escape_markdown_cell(exe_name)
    safe_notes = escape_markdown_cell(notes)
    safe_last_checked = escape_markdown_cell(last_checked)
    safe_mod_version = escape_markdown_cell(mod_version)
    new_row = f"| {safe_app} | `{safe_exe}` | {safe_notes} | {safe_last_checked} | {safe_mod_version} |"

    updated_existing = False
    row_pattern = re.compile(r"^\|\s*(?:\\.|[^|])*?\s*\|\s*`?([^`|]+?)`?\s*\|")
    for idx in range(2, len(minor_lines)):
        match = row_pattern.match(minor_lines[idx])
        if match and match.group(1).strip().lower() == exe_name.lower():
            minor_lines[idx] = new_row
            updated_existing = True
            break

    if not updated_existing:
        minor_lines.append(new_row)

    content = update_block(content, MINOR_START, MINOR_END, "\n".join(minor_lines))

    # 4. Write README.md (UTF-8, LF)
    with README_PATH.open("w", encoding="utf-8", newline="\n") as handle:
        handle.write(content)

    action_verb = "Updated" if updated_existing else "Added"
    print(f"\n{action_verb} minor note for '{app_name}' ({exe_name}) in README.md.")

    if args.no_commit:
        print("Skipping git commit and push (--no-commit).")
        return 0

    # 5. Commit and push automatically
    status = run_git("status", "--porcelain", "--", "README.md", capture=True)
    if not status.stdout.strip():
        print("No changes to README.md; skipping commit and push.")
        return 0

    commit_verb = "Update" if updated_existing else "Add"
    commit_msg = f"{commit_verb} minor note for {app_name} ({exe_name})"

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
