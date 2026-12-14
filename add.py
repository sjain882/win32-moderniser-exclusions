#!/usr/bin/env python3
"""Interactive helper to add/update an exclusion in README.md and push to git."""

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


def normalize_list_choice(choice: str) -> str | None:
    mapping = {
        "": "both",
        "b": "both",
        "both": "both",
        "d": "dark",
        "dark": "dark",
        "p": "process",
        "process": "process",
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
        description="Add or update an exclusion entry in README.md, commit, and push."
    )
    parser.add_argument("--app", dest="app_name", help="Application name")
    parser.add_argument("--exe", dest="exe_name", help="Executable name (e.g. App.exe)")
    parser.add_argument("--reason", help="Reason for excluding the app")
    parser.add_argument("--last-checked", dest="last_checked", help="Date last checked (default: today YYYY-MM-DD)")
    parser.add_argument("--mod-version", dest="mod_version", help="Last tested on mod version")
    parser.add_argument(
        "--list",
        dest="target_list",
        choices=["both", "dark", "process", "b", "d", "p"],
        help="Which exclusion list(s) to update (default: prompt)",
    )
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

    table_block = extract_block(content, TABLE_START, TABLE_END)
    table_lines = [line for line in table_block.split("\n") if line.strip()]

    default_mod_version = "TBD"
    last_col_pattern = re.compile(r"\|\s*([^|]+?)\s*\|$")
    for line in reversed(table_lines[2:]):
        match = last_col_pattern.search(line)
        if match:
            ver = match.group(1).strip()
            if ver and ver.lower() != "tbd":
                default_mod_version = ver
                break

    # 2. Gather inputs in order: app name, exe name, reason, last checked, mod version (+ list choice)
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
        else prompt_with_default("Last tested on mod version", default_mod_version)
    )

    list_mode: str | None = None
    if args.target_list:
        list_mode = normalize_list_choice(args.target_list)
    else:
        while list_mode is None:
            try:
                raw_choice = input(
                    "Add to exclusion list? [B]oth / [D]ark mode only / [P]rocess only (default: B): "
                )
            except EOFError:
                print("\nAborted.", file=sys.stderr)
                return 1
            list_mode = normalize_list_choice(raw_choice)
            if list_mode is None:
                print("Please enter B, D, or P (or press Enter for Both).")

    add_to_dark = list_mode in ("both", "dark")
    add_to_proc = list_mode in ("both", "process")

    # 3. Update table section
    safe_app = escape_markdown_cell(app_name)
    safe_exe = escape_markdown_cell(exe_name)
    safe_reason = escape_markdown_cell(reason)
    safe_last_checked = escape_markdown_cell(last_checked)
    safe_mod_version = escape_markdown_cell(mod_version)
    new_row = f"| {safe_app} | `{safe_exe}` | {safe_reason} | {safe_last_checked} | {safe_mod_version} |"

    updated_existing = False
    row_pattern = re.compile(r"^\|\s*(?:\\.|[^|])*?\s*\|\s*`?([^`|]+?)`?\s*\|")
    for idx in range(2, len(table_lines)):
        match = row_pattern.match(table_lines[idx])
        if match and match.group(1).strip().lower() == exe_name.lower():
            table_lines[idx] = new_row
            updated_existing = True
            break

    if not updated_existing:
        table_lines.append(new_row)

    content = update_block(content, TABLE_START, TABLE_END, "\n".join(table_lines))

    # 4. Update DarkModeExcludeList section
    if add_to_dark:
        dark_block = extract_block(content, DARK_START, DARK_END)
        dark_lines = dark_block.split("\n")

        target_pattern = re.compile(r"^\s*-\s*target:\s*(.+?)\s*$")
        exists_in_dark = any(
            (m := target_pattern.match(line)) and m.group(1).strip().lower() == exe_name.lower()
            for line in dark_lines
        )

        if not exists_in_dark:
            closing_idx = next(
                (i for i in range(len(dark_lines) - 1, -1, -1) if dark_lines[i].strip() == "```"),
                -1,
            )
            if closing_idx < 0:
                raise ValueError("Malformed DarkModeExcludeList code block in README.md")
            dark_lines.insert(closing_idx, f"  - target: {exe_name}")
            content = update_block(content, DARK_START, DARK_END, "\n".join(dark_lines))

    # 5. Update Process Exclusion List section
    if add_to_proc:
        proc_block = extract_block(content, PROC_START, PROC_END)
        proc_lines = proc_block.split("\n")

        exists_in_proc = any(
            not line.strip().startswith("```") and line.strip().lower() == exe_name.lower()
            for line in proc_lines
        )

        if not exists_in_proc:
            closing_idx = next(
                (i for i in range(len(proc_lines) - 1, -1, -1) if proc_lines[i].strip() == "```"),
                -1,
            )
            if closing_idx < 0:
                raise ValueError("Malformed Process Exclusion List code block in README.md")
            proc_lines.insert(closing_idx, exe_name)
            content = update_block(content, PROC_START, PROC_END, "\n".join(proc_lines))

    # 6. Write README.md (UTF-8, LF)
    with README_PATH.open("w", encoding="utf-8", newline="\n") as handle:
        handle.write(content)

    action_verb = "Updated" if updated_existing else "Added"
    print(f"\n{action_verb} '{app_name}' ({exe_name}) in README.md.")

    if args.no_commit:
        print("Skipping git commit and push (--no-commit).")
        return 0

    # 7. Commit and push automatically
    status = run_git("status", "--porcelain", "--", "README.md", capture=True)
    if not status.stdout.strip():
        print("No changes to README.md; skipping commit and push.")
        return 0

    commit_verb = "Update" if updated_existing else "Add"
    commit_msg = f"{commit_verb} {app_name} ({exe_name}) to exclusions"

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
