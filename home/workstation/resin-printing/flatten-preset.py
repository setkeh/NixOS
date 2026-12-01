#!/usr/bin/env python3
"""Flatten a PrusaSlicer preset that inherits from a vendor bundle into a standalone one.

    flatten-preset.py <vendor bundle .ini> <section type> <preset .ini>

Walks the preset's `inherits` chain through the bundle (parents separated by `;`, later
parents and the preset itself win), then prints the merged keys sorted, without `inherits`.
Used once to produce the files in profiles/; rerun it when updating them.
"""
import sys


def read_sections(path):
    sections, current = {}, None
    for line in open(path, encoding="utf-8"):
        line = line.rstrip("\n")
        if line.startswith("[") and line.endswith("]"):
            current = sections.setdefault(line[1:-1], {})
        elif current is not None and " = " in line and not line.startswith(("#", ";")):
            key, value = line.split(" = ", 1)
            current[key] = value
        elif current is not None and line.endswith(" =") and not line.startswith(("#", ";")):
            current[line[:-2]] = ""
    return sections


def read_preset(path):
    keys = {}
    for line in open(path, encoding="utf-8"):
        line = line.rstrip("\n")
        if line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        keys[key.strip()] = value.strip()
    return keys


def resolve(bundle, kind, keys):
    merged = {}
    for parent in filter(None, (p.strip() for p in keys.get("inherits", "").split(";"))):
        name = f"{kind}:{parent}"
        if name not in bundle:
            sys.exit(f"parent [{name}] not in the vendor bundle")
        merged.update(resolve(bundle, kind, bundle[name]))
    merged.update(keys)
    merged.pop("inherits", None)
    return merged


bundle_path, kind, preset_path = sys.argv[1:]
flat = resolve(read_sections(bundle_path), kind, read_preset(preset_path))
for key in sorted(flat):
    print(f"{key} = {flat[key]}")
