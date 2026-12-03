#!/usr/bin/env python3
"""Ensure imported textures use the correct colour space and normal-map mode.

Godot creates .import sidecars on the first --import pass. This script is
idempotent and is run once before the final import in CI.
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def patch(path: Path) -> bool:
    text = path.read_text(encoding="utf-8")
    is_normal = path.name == "normal.png.import"
    wanted = {
        "compress/normal_map": "1" if is_normal else "0",
        "mipmaps/generate": "true",
        "process/normal_map_invert_y": "false",
    }
    lines = text.splitlines()
    seen = set()
    out = []
    for line in lines:
        replaced = False
        for key, value in wanted.items():
            if line.startswith(key + "="):
                out.append(f"{key}={value}")
                seen.add(key)
                replaced = True
                break
        if not replaced:
            out.append(line)
    if "[params]" in out:
        idx = out.index("[params]") + 1
        for key, value in wanted.items():
            if key not in seen:
                out.insert(idx, f"{key}={value}")
                idx += 1
    new_text = "\n".join(out) + "\n"
    if new_text != text:
        path.write_text(new_text, encoding="utf-8")
        return True
    return False


def main() -> None:
    changed = 0
    for path in (ROOT / "assets").rglob("*.png.import"):
        if patch(path):
            changed += 1
    print(f"configured {changed} texture import files")


if __name__ == "__main__":
    main()