#!/usr/bin/env python3
"""Static validation for the Zabbix template exports in this repository."""

from __future__ import annotations

import re
import sys
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any, Iterable

import yaml


ROOT = Path(__file__).resolve().parents[1]
TEMPLATE_GLOB = "templates/template_*/*/template_*.yaml"
UUID_RE = re.compile(r"^[0-9a-f]{32}$")
TRIGGER_ITEM_RE = re.compile(r"/([^/]+)/([^),\s]+)")
VERSION_DIR_RE = re.compile(r"^\d+\.\d+$")
ALLOWED_VERSION_FILES = {"README.md"}
SAFE_COMMUNITY_DEFAULTS = {"public", "CHANGE_ME"}
CANONICAL_GROUP_UUIDS = {
    "Templates/Server hardware": "e960332b3f6c46a1956486d4f3f99fce",
}


class ValidationError(RuntimeError):
    """Raised when a template violates a repository invariant."""


def walk(value: Any, path: str = "root") -> Iterable[tuple[str, dict[str, Any]]]:
    if isinstance(value, dict):
        yield path, value
        for key, child in value.items():
            yield from walk(child, f"{path}.{key}")
    elif isinstance(value, list):
        for index, child in enumerate(value):
            yield from walk(child, f"{path}[{index}]")


def fail(path: Path, message: str) -> None:
    raise ValidationError(f"{path.relative_to(ROOT)}: {message}")


def validate_layout(path: Path) -> None:
    relative = path.relative_to(ROOT)
    if len(relative.parts) != 4 or relative.parts[0] != "templates":
        fail(path, "template must be stored under templates/template_name/X.X/")

    template_dir, version_dir, filename = relative.parts[1:]
    if not template_dir.startswith("template_"):
        fail(path, "template directory must start with 'template_'")
    if not VERSION_DIR_RE.fullmatch(version_dir):
        fail(path, "version directory must use the X.X format")
    if filename != f"{template_dir}.yaml":
        fail(path, "YAML filename must match its template directory")
    if not path.with_name("README.md").is_file():
        fail(path, "version directory is missing README.md")

    unexpected = {
        child.name
        for child in path.parent.iterdir()
        if child.is_file()
        and child.name != filename
        and child.name not in ALLOWED_VERSION_FILES
    }
    if unexpected:
        fail(path, f"unexpected files in version directory: {sorted(unexpected)}")


def validate_template(path: Path) -> dict[str, Any]:
    validate_layout(path)
    text = path.read_text(encoding="utf-8")
    if "\t" in text:
        fail(path, "tabs are not allowed")
    trailing_lines = [
        number
        for number, line in enumerate(text.splitlines(), start=1)
        if line.rstrip() != line
    ]
    if trailing_lines:
        fail(path, f"trailing whitespace on lines {trailing_lines[:10]}")

    try:
        document = yaml.safe_load(text)
    except yaml.YAMLError as exc:
        fail(path, f"invalid YAML: {exc}")

    if not isinstance(document, dict) or not isinstance(document.get("zabbix_export"), dict):
        fail(path, "missing zabbix_export root mapping")
    export = document["zabbix_export"]
    version = str(export.get("version", ""))
    if version != path.parent.name:
        fail(path, f"export version {version!r} does not match directory {path.parent.name!r}")

    templates = export.get("templates")
    if not isinstance(templates, list) or len(templates) != 1:
        fail(path, "each file must export exactly one template")
    template = templates[0]
    if not isinstance(template, dict):
        fail(path, "template entry must be a mapping")

    vendor = template.get("vendor")
    if vendor != {"name": "CiberStorm", "version": f"{version}-0"}:
        fail(path, f"vendor metadata must be CiberStorm {version}-0")

    nodes = list(walk(document))
    uuid_locations: defaultdict[str, list[str]] = defaultdict(list)
    for node_path, node in nodes:
        uuid = node.get("uuid")
        if uuid is None:
            continue
        if not isinstance(uuid, str) or not UUID_RE.fullmatch(uuid):
            fail(path, f"invalid UUID {uuid!r} at {node_path}")
        uuid_locations[uuid].append(node_path)
    duplicate_uuids = {
        uuid: locations
        for uuid, locations in uuid_locations.items()
        if len(locations) > 1
    }
    if duplicate_uuids:
        fail(path, f"duplicate UUIDs: {duplicate_uuids}")

    keyed_nodes = [node for _, node in walk(template) if isinstance(node.get("key"), str)]
    key_counts = Counter(node["key"] for node in keyed_nodes)
    duplicate_keys = sorted(key for key, count in key_counts.items() if count > 1)
    if duplicate_keys:
        fail(path, f"duplicate item or discovery keys: {duplicate_keys}")
    keys = set(key_counts)

    value_maps = {
        value_map.get("name")
        for value_map in template.get("valuemaps", [])
        if isinstance(value_map, dict)
    }
    missing_value_maps = []
    expressions: list[tuple[str, str]] = []
    for node_path, node in walk(template):
        value_map = node.get("valuemap")
        if isinstance(value_map, dict) and value_map.get("name") not in value_maps:
            missing_value_maps.append((node_path, value_map.get("name")))
        expression = node.get("expression")
        if isinstance(expression, str):
            expressions.append((node_path, expression))
    if missing_value_maps:
        fail(path, f"missing value-map references: {missing_value_maps}")

    template_name = template.get("template")
    bad_references = []
    reference_count = 0
    for node_path, expression in expressions:
        for match in TRIGGER_ITEM_RE.finditer(expression):
            reference_count += 1
            referenced_template, referenced_key = match.groups()
            if referenced_template != template_name or referenced_key not in keys:
                bad_references.append(
                    (node_path, referenced_template, referenced_key)
                )
    if bad_references:
        fail(path, f"broken trigger item references: {bad_references}")

    macros = {
        macro.get("macro"): macro
        for macro in template.get("macros", [])
        if isinstance(macro, dict)
    }
    community = macros.get("{$SNMP_COMMUNITY}")
    if not community or community.get("value") not in SAFE_COMMUNITY_DEFAULTS:
        fail(path, "{$SNMP_COMMUNITY} must use a non-sensitive public placeholder")

    groups = export.get("template_groups")
    if not isinstance(groups, list) or not groups:
        fail(path, "template_groups must contain at least one group")
    group_names = {group.get("name") for group in groups if isinstance(group, dict)}
    linked_groups = {
        group.get("name")
        for group in template.get("groups", [])
        if isinstance(group, dict)
    }
    if not linked_groups or not linked_groups.issubset(group_names):
        fail(path, "template group links do not match exported template_groups")

    discovery_rules = template.get("discovery_rules", [])
    prototypes = sum(
        len(rule.get("item_prototypes", []))
        for rule in discovery_rules
        if isinstance(rule, dict)
    )
    return {
        "path": path,
        "export": export,
        "template": template,
        "uuids": set(uuid_locations),
        "group_uuids": {
            group["name"]: group["uuid"]
            for group in groups
            if isinstance(group, dict) and "name" in group and "uuid" in group
        },
        "stats": {
            "items": len(template.get("items", [])),
            "discovery_rules": len(discovery_rules),
            "item_prototypes": prototypes,
            "expressions": len(expressions),
            "trigger_references": reference_count,
            "value_maps": len(value_maps),
            "uuids": len(uuid_locations),
            "keys": len(keys),
        },
    }


def validate_cross_template(results: list[dict[str, Any]]) -> None:
    group_uuids: defaultdict[str, set[str]] = defaultdict(set)
    non_group_uuids: defaultdict[str, list[Path]] = defaultdict(list)

    for result in results:
        for name, uuid in result["group_uuids"].items():
            group_uuids[name].add(uuid)
        group_values = set(result["group_uuids"].values())
        for uuid in result["uuids"] - group_values:
            non_group_uuids[uuid].append(result["path"])

    inconsistent_groups = {
        name: sorted(uuids)
        for name, uuids in group_uuids.items()
        if len(uuids) > 1
    }
    if inconsistent_groups:
        raise ValidationError(
            f"template group names use inconsistent UUIDs: {inconsistent_groups}"
        )

    noncanonical_groups = {
        name: sorted(uuids)
        for name, uuids in group_uuids.items()
        if name in CANONICAL_GROUP_UUIDS
        and uuids != {CANONICAL_GROUP_UUIDS[name]}
    }
    if noncanonical_groups:
        raise ValidationError(
            f"template groups do not use canonical Zabbix UUIDs: "
            f"{noncanonical_groups}"
        )

    collisions = {
        uuid: [str(path.relative_to(ROOT)) for path in paths]
        for uuid, paths in non_group_uuids.items()
        if len(paths) > 1
    }
    if collisions:
        raise ValidationError(f"cross-template UUID collisions: {collisions}")


def main() -> int:
    paths = sorted(ROOT.glob(TEMPLATE_GLOB))
    if not paths:
        print(f"ERROR: no templates matched {TEMPLATE_GLOB}", file=sys.stderr)
        return 1

    try:
        results = [validate_template(path) for path in paths]
        validate_cross_template(results)
    except (OSError, ValidationError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    for result in results:
        stats = ", ".join(
            f"{name}={value}" for name, value in result["stats"].items()
        )
        print(f"OK {result['path'].relative_to(ROOT)}: {stats}")
    print(f"Validated {len(results)} Zabbix templates successfully.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
