#!/usr/bin/env python3
"""Проверяет, что каждый русский литерал в Swift-коде есть ключом в Localizable.xcstrings.

Использование: python3 Tools/check_l10n.py [--strict]
Выход 1 при --strict и непустом списке пропусков.
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "App/Resources/Localizable.xcstrings"
SOURCES = [ROOT / "App", ROOT / "Shared", ROOT / "Widget"]

CYRILLIC = re.compile(r"[А-Яа-яЁё]")
STRING_LITERAL = re.compile(r'"((?:[^"\\\n]|\\.)*)"')

# Данные, а не UI: названия станций, имена, тестовые фикстуры.
SKIP_FILES = {
    "DemoData.swift",
    "Models.swift",
    "Fixtures.swift",
    "EngineTests.swift",
    "FormatTests.swift",
    "CodecTests.swift",
    "ProvidersTests.swift",
    "check_l10n.py",
}
# Ключи-форматы и служебные строки.
SKIP_LITERALS = {"ru", "ru_RU", "ru_RU@calendar=gregorian", "Россия"}


def catalog_keys() -> set[str]:
    data = json.loads(CATALOG.read_text(encoding="utf-8"))
    return set(data.get("strings", {}).keys())


def swift_literals(path: Path) -> list[tuple[int, str]]:
    out: list[tuple[int, str]] = []
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
        stripped = line.lstrip()
        if stripped.startswith("//") or stripped.startswith("///"):
            continue
        for match in STRING_LITERAL.finditer(line):
            value = match.group(1)
            if value in SKIP_LITERALS:
                continue
            if CYRILLIC.search(value):
                out.append((number, value))
    return out


def main() -> int:
    keys = catalog_keys()
    missing: list[tuple[str, int, str]] = []
    for source_root in SOURCES:
        for path in sorted(source_root.rglob("*.swift")):
            if path.name in SKIP_FILES:
                continue
            for number, value in swift_literals(path):
                if value not in keys:
                    missing.append((str(path.relative_to(ROOT)), number, value))

    if not missing:
        print(f"l10n ok: {len(keys)} keys")
        return 0

    print(f"l10n: {len(missing)} literals missing from catalog")
    for path, number, value in missing:
        print(f"  {path}:{number}: {value}")
    return 1 if "--strict" in sys.argv else 0


if __name__ == "__main__":
    raise SystemExit(main())
