#!/usr/bin/env python3
"""Antigravity PostToolUse hook for ObtainiumPlus.

Runs fast local Dart syntax verification after .dart edits and translation JSON
validation after translation edits. Emits valid protojson ({} when clean).
"""

import json
import os
import subprocess
import sys


def main() -> None:
    try:
        payload = json.load(sys.stdin)
    except Exception:
        print("{}")
        return

    tool_args = (payload.get("toolCall") or {}).get("args") or {}
    path = str(tool_args.get("Path") or tool_args.get("path") or "")
    repo_root = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))

    errors = []
    if path.endswith(".dart"):
        proc = subprocess.run(
            ["bash", "scripts/dev/check-syntax.sh"],
            cwd=repo_root,
            capture_output=True,
            text=True,
        )
        if proc.returncode != 0:
            out = (proc.stdout + "\n" + proc.stderr).strip()
            errors.append(f"Dart syntax check failed:\n{out}")
    elif "assets/translations/" in path and path.endswith(".json"):
        proc = subprocess.run(
            ["python3", "scripts/dev/check-translations.py"],
            cwd=repo_root,
            capture_output=True,
            text=True,
        )
        if proc.returncode != 0:
            out = (proc.stdout + "\n" + proc.stderr).strip()
            errors.append(f"Translation validation failed:\n{out}")

    if errors:
        print(
            json.dumps(
                {
                    "overwriteResult": (
                        "Edit saved, but post-edit check reported issues:\n\n"
                        + "\n\n".join(errors)
                    )
                }
            )
        )
    else:
        print("{}")


if __name__ == "__main__":
    main()
