#!/usr/bin/env python3
"""Validate SFT / DPO JSONL files before spending GPU time.

    python3 training/scripts/validate_data.py training/data/*.jsonl

Checks structure, empty or duplicate rows, and obvious placeholders.
Exit code is non-zero if anything is wrong.
"""

from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

ROLES = {"system", "user", "assistant", "tool"}
PLACEHOLDERS = ("TODO", "FIXME", "lorem ipsum", "<insert", "REPLACE_ME")


def canonical(obj: dict) -> str:
    return json.dumps(obj, sort_keys=True, ensure_ascii=False)


def sft_texts(obj: dict) -> list[str]:
    messages = obj.get("messages")
    if not isinstance(messages, list):
        return []
    return [m["content"] for m in messages
            if isinstance(m, dict) and isinstance(m.get("content"), str)]


def dpo_texts(obj: dict) -> list[str]:
    return [obj[k] for k in ("prompt", "chosen", "rejected")
            if isinstance(obj.get(k), str)]


def check_sft(obj: dict) -> list[str]:
    errors: list[str] = []
    messages = obj.get("messages")
    if not isinstance(messages, list) or len(messages) < 2:
        return ["messages must be a list with at least a user and an assistant turn"]
    roles = []
    for index, message in enumerate(messages):
        if not isinstance(message, dict):
            errors.append(f"message {index} is not an object")
            continue
        role = message.get("role")
        roles.append(role)
        if role not in ROLES:
            errors.append(f"message {index} has unknown role {role!r}")
        content = message.get("content")
        if not isinstance(content, str) or not content.strip():
            errors.append(f"message {index} has empty content")
    if "user" not in roles:
        errors.append("no user turn")
    if "assistant" not in roles:
        errors.append("no assistant turn")
    return errors


def check_dpo(obj: dict) -> list[str]:
    errors: list[str] = []
    for key in ("prompt", "chosen", "rejected"):
        value = obj.get(key)
        if not isinstance(value, str) or not value.strip():
            errors.append(f"{key} is missing or empty")
    if obj.get("chosen") == obj.get("rejected") and obj.get("chosen"):
        errors.append("chosen and rejected are identical")
    return errors


def detect(obj: dict) -> str | None:
    if "messages" in obj:
        return "sft"
    if all(k in obj for k in ("prompt", "chosen", "rejected")):
        return "dpo"
    return None


def main(paths: list[str]) -> int:
    if not paths:
        print("usage: validate_data.py FILE.jsonl [FILE.jsonl ...]", file=sys.stderr)
        return 2

    failed = 0
    for raw_path in paths:
        path = Path(raw_path)
        if not path.is_file():
            print(f"FAIL {path}: not a file")
            failed += 1
            continue

        errors: list[str] = []
        warnings: list[str] = []
        seen: dict[str, int] = {}
        kinds: set[str] = set()
        lengths: list[int] = []
        rows = 0

        for lineno, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            if not line.strip():
                continue
            rows += 1
            try:
                obj = json.loads(line)
            except json.JSONDecodeError as exc:
                errors.append(f"line {lineno}: invalid JSON: {exc}")
                continue
            if not isinstance(obj, dict):
                errors.append(f"line {lineno}: top level must be an object")
                continue

            kind = detect(obj)
            if kind is None:
                errors.append(f"line {lineno}: not an SFT or DPO row")
                continue
            kinds.add(kind)
            errors.extend(f"line {lineno}: {e}"
                          for e in (check_sft(obj) if kind == "sft" else check_dpo(obj)))

            text = " ".join(sft_texts(obj) if kind == "sft" else dpo_texts(obj))
            lengths.append(len(text))
            for marker in PLACEHOLDERS:
                if marker.lower() in text.lower():
                    warnings.append(f"line {lineno}: contains placeholder {marker!r}")

            digest = hashlib.sha256(canonical(obj).encode()).hexdigest()
            if digest in seen:
                warnings.append(f"line {lineno}: duplicate of line {seen[digest]}")
            else:
                seen[digest] = lineno

        if len(kinds) > 1:
            errors.append("file mixes SFT and DPO rows; keep them separate")
        if rows == 0:
            errors.append("file is empty")

        status = "FAIL" if errors else "ok"
        avg = sum(lengths) // len(lengths) if lengths else 0
        peak = max(lengths) if lengths else 0
        print(f"{status:<4} {path}  rows={rows}  kind={','.join(sorted(kinds)) or '?'}  "
              f"avg_chars={avg}  max_chars={peak}")
        for warning in warnings:
            print(f"  warn: {warning}")
        for error in errors:
            print(f"  error: {error}")
        if errors:
            failed += 1

    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
