#!/usr/bin/env python3
"""Parse repository YAML and JSON with duplicate-key rejection."""

from __future__ import annotations

import json
import pathlib
import sys

try:
    import yaml
except ImportError:
    print("error: PyYAML is required (install ansible/requirements.txt)", file=sys.stderr)
    raise SystemExit(127)


class UniqueKeyLoader(yaml.SafeLoader):
    pass


def construct_mapping(loader: yaml.Loader, node: yaml.Node, deep: bool = False) -> dict:
    mapping: dict = {}
    for key_node, value_node in node.value:
        key = loader.construct_object(key_node, deep=deep)
        if key in mapping:
            raise yaml.constructor.ConstructorError(
                "while constructing a mapping",
                node.start_mark,
                f"duplicate key: {key!r}",
                key_node.start_mark,
            )
        mapping[key] = loader.construct_object(value_node, deep=deep)
    return mapping


UniqueKeyLoader.add_constructor(
    yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, construct_mapping
)

root = pathlib.Path(__file__).resolve().parents[2]
excluded_parts = {".git", ".terraform", ".collections", "charts", "templates"}
failures: list[str] = []
counts = {"yaml": 0, "json": 0}


def _unique_json(path: pathlib.Path, pairs: list[tuple[str, object]]) -> dict:
    result: dict = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"duplicate JSON key {key!r} in {path}")
        result[key] = value
    return result


for path in sorted(root.rglob("*")):
    if not path.is_file() or any(part in excluded_parts for part in path.parts):
        continue
    try:
        if path.suffix in {".yaml", ".yml"}:
            with path.open(encoding="utf-8") as stream:
                list(yaml.load_all(stream, Loader=UniqueKeyLoader))
            counts["yaml"] += 1
        elif path.suffix == ".json":
            with path.open(encoding="utf-8") as stream:
                json.load(stream, object_pairs_hook=lambda pairs: _unique_json(path, pairs))
            counts["json"] += 1
    except Exception as exc:  # report every parse failure before exiting
        failures.append(f"{path.relative_to(root)}: {exc}")

if failures:
    print("Structured-file validation failed:", file=sys.stderr)
    print("\n".join(failures), file=sys.stderr)
    raise SystemExit(1)

print(f"Parsed {counts['yaml']} YAML and {counts['json']} JSON files.")
