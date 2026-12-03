#!/usr/bin/env python3
"""Проверка иконок приложения: размер, режим, наличие всех наборов.

Иконки — готовое художественное решение (см. App/Assets.xcassets), поэтому
CI не генерирует их, а только валидирует. Скрипт Tools/make_icon.py остаётся
как история процедурного варианта, но в сборке не участвует.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
ASSETS = ROOT / "App/Assets.xcassets"

SETS = [
    ("AppIcon.appiconset", ["icon-default.png", "icon-dark.png", "icon-tinted.png"]),
    ("AppIconAmber.appiconset", ["icon.png"]),
    ("AppIconLavender.appiconset", ["icon.png"]),
    ("AppIconTeal.appiconset", ["icon.png"]),
    ("AppIconRose.appiconset", ["icon.png"]),
    ("AppIconBlue.appiconset", ["icon.png"]),
    ("AppIconGreen.appiconset", ["icon.png"]),
    ("AppIconGrey.appiconset", ["icon.png"]),
]

SIZE = 1024


def main() -> int:
    problems: list[str] = []

    for folder, names in SETS:
        path = ASSETS / folder
        contents = path / "Contents.json"
        if not contents.exists():
            problems.append(f"{folder}: missing Contents.json")
        else:
            try:
                json.loads(contents.read_text(encoding="utf-8"))
            except Exception as exc:  # noqa: BLE001
                problems.append(f"{folder}/Contents.json: {exc}")

        for name in names:
            png = path / name
            if not png.exists():
                problems.append(f"{folder}/{name}: missing")
                continue
            try:
                with Image.open(png) as im:
                    if im.size != (SIZE, SIZE):
                        problems.append(f"{folder}/{name}: {im.size} != {SIZE}²")
                    if im.mode != "RGB":
                        problems.append(f"{folder}/{name}: mode {im.mode}, expected RGB")
            except Exception as exc:  # noqa: BLE001
                problems.append(f"{folder}/{name}: {exc}")

    if problems:
        for item in problems:
            print(f"FAIL {item}")
        print(f"check failed: {len(problems)} problem(s)")
        return 1

    print("icons ok: 8 sets, 10 PNG 1024² RGB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
