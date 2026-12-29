#!/usr/bin/env python3
"""Validate Apple .strings files. Uses plutil when available."""

from __future__ import annotations

import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FILES = sorted(ROOT.glob("TamyrFlow/*.lproj/Localizable.strings"))


def lint_with_parser(path: Path) -> list[str]:
    raw = path.read_bytes()
    if raw.startswith(b"\xef\xbb\xbf"):
        return [f"{path}: UTF-8 BOM is not allowed"]
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError as exc:
        return [f"{path}: not valid UTF-8 ({exc})"]

    issues: list[str] = []
    i = 0
    n = len(text)
    line = 1

    def parse_string(index: int, current_line: int, start_line: int) -> tuple[int, int]:
        if index >= n or text[index] != '"':
            raise ValueError(f"{path}:{start_line}: expected quoted string")
        index += 1
        while index < n:
            char = text[index]
            if char == "\\":
                if index + 1 >= n:
                    raise ValueError(f"{path}:{start_line}: trailing backslash")
                index += 2
                continue
            if char == '"':
                return index + 1, current_line
            if char == "\n":
                current_line += 1
            index += 1
        raise ValueError(f"{path}:{start_line}: unterminated string")

    while i < n:
        if text[i] == "\n":
            line += 1
            i += 1
            continue
        if text[i].isspace():
            i += 1
            continue
        if text.startswith("//", i):
            while i < n and text[i] != "\n":
                i += 1
            continue
        if text.startswith("/*", i):
            i += 2
            while i < n - 1 and not text.startswith("*/", i):
                if text[i] == "\n":
                    line += 1
                i += 1
            if i >= n - 1:
                issues.append(f"{path}:{line}: unterminated comment")
                break
            i += 2
            continue

        start_line = line
        try:
            i, line = parse_string(i, line, start_line)
            while i < n and text[i] in " \t":
                i += 1
            if i >= n or text[i] != "=":
                raise ValueError(f"{path}:{start_line}: expected =")
            i += 1
            while i < n and text[i] in " \t":
                i += 1
            i, line = parse_string(i, line, start_line)
            while i < n and text[i] in " \t":
                i += 1
            if i >= n or text[i] != ";":
                raise ValueError(f"{path}:{start_line}: missing semicolon")
            i += 1
        except ValueError as exc:
            issues.append(str(exc))
            break
    return issues


def main() -> int:
    if not FILES:
        print("No Localizable.strings files found", file=sys.stderr)
        return 1

    plutil = shutil.which("plutil")
    failures = 0
    for path in FILES:
        if plutil:
            result = subprocess.run(
                [plutil, "-lint", str(path)],
                capture_output=True,
                text=True,
            )
            if result.returncode != 0:
                failures += 1
                sys.stderr.write(result.stdout)
                sys.stderr.write(result.stderr)
                continue
        issues = lint_with_parser(path)
        if issues:
            failures += 1
            for issue in issues:
                print(issue, file=sys.stderr)
        else:
            print(f"{path}: OK")
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
