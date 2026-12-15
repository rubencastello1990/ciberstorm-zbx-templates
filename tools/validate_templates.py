#!/usr/bin/env python3
"""Static, repository-specific validation for the published Zabbix templates."""

from __future__ import annotations

import copy
import hashlib
import json
import re
import shutil
import subprocess
import sys
from collections import Counter
from pathlib import Path
from typing import Any, Iterator

import yaml


ROOT = Path(__file__).resolve().parents[1]
VEEAM_DIR = ROOT / "Veeam-v13"
TEMPLATE_DIR = VEEAM_DIR / "templates"
UPSTREAM_FILE = VEEAM_DIR / "upstream" / "template_veeam_backup_replication_http_zabbix_7.4.yaml"
HTTP_ENABLED = TEMPLATE_DIR / "template_veeam_backup_replication_http_v13.yaml"
HTTP_DISABLED = TEMPLATE_DIR / "template_veeam_backup_replication_http_v13_sessions_disabled.yaml"
EXPECTED_UPSTREAM_SHA256 = "889f3b2cc19e25154c76a2e1a43c964b0abe78e306795c117ad798c96704a52a"
UUID_RE = re.compile(r"[0-9a-f]{32}")
USER_MACRO_RE = re.compile(r"\{\$[A-Z0-9_.]+\}")
EXPRESSION_TEMPLATE_RE = re.compile(r"/([^/\n]+)/")


class ValidationError(Exception):
    pass


def walk(value: Any, location: str = "root") -> Iterator[tuple[str, Any]]:
    yield location, value
    if isinstance(value, dict):
        for key, child in value.items():
            yield from walk(child, f"{location}/{key}")
    elif isinstance(value, list):
        for index, child in enumerate(value):
            yield from walk(child, f"{location}[{index}]")


def load_yaml(path: Path) -> dict[str, Any]:
    try:
        raw = path.read_bytes()
        text = raw.decode("utf-8-sig")
    except (OSError, UnicodeError) as error:
        raise ValidationError(f"{path.relative_to(ROOT)}: not valid UTF-8: {error}") from error

    try:
        data = yaml.safe_load(text)
    except yaml.YAMLError as error:
        raise ValidationError(f"{path.relative_to(ROOT)}: invalid YAML: {error}") from error

    if not isinstance(data, dict):
        raise ValidationError(f"{path.relative_to(ROOT)}: YAML root must be a mapping")
    return data


def get_template(data: dict[str, Any], path: Path) -> dict[str, Any]:
    export = data.get("zabbix_export")
    if not isinstance(export, dict) or export.get("version") != "7.4":
        raise ValidationError(f"{path.relative_to(ROOT)}: expected zabbix_export.version 7.4")

    templates = export.get("templates")
    if not isinstance(templates, list) or len(templates) != 1 or not isinstance(templates[0], dict):
        raise ValidationError(f"{path.relative_to(ROOT)}: expected exactly one template")
    return templates[0]


def validate_javascript(path: Path, data: dict[str, Any]) -> int:
    node = shutil.which("node")
    if node is None:
        print(f"WARN {path.relative_to(ROOT)}: Node.js unavailable; JavaScript syntax check skipped")
        return 0

    blocks: list[tuple[str, str]] = []
    for location, value in walk(data):
        if not isinstance(value, dict):
            continue
        if value.get("type") == "SCRIPT" and isinstance(value.get("params"), str):
            blocks.append((f"{location}/params", value["params"]))
        preprocessing = value.get("preprocessing")
        if not isinstance(preprocessing, list):
            continue
        for index, step in enumerate(preprocessing):
            if not isinstance(step, dict) or step.get("type") != "JAVASCRIPT":
                continue
            parameters = step.get("parameters")
            if isinstance(parameters, list) and parameters and isinstance(parameters[0], str):
                blocks.append((f"{location}/preprocessing[{index}]", parameters[0]))

    for location, source in blocks:
        wrapped = f"function __zabbix(value) {{\n{source}\n}}\n"
        result = subprocess.run(
            [node, "--check", "-"],
            input=wrapped,
            text=True,
            capture_output=True,
            check=False,
        )
        if result.returncode:
            detail = result.stderr.strip() or "unknown syntax error"
            raise ValidationError(f"{path.relative_to(ROOT)}:{location}: {detail}")
    return len(blocks)


def validate_template_file(path: Path, require_ciberstorm_vendor: bool) -> dict[str, Any]:
    data = load_yaml(path)
    template = get_template(data, path)
    relative = path.relative_to(ROOT)

    uuids: list[str] = []
    entity_keys: list[str] = []
    expressions: list[str] = []
    for location, value in walk(data):
        if not isinstance(value, dict):
            continue
        if "uuid" in value:
            uuid = str(value["uuid"])
            if not UUID_RE.fullmatch(uuid):
                raise ValidationError(f"{relative}:{location}: invalid UUID {uuid!r}")
            uuids.append(uuid)
        if "uuid" in value and "key" in value:
            entity_keys.append(str(value["key"]))
        if isinstance(value.get("expression"), str):
            expressions.append(value["expression"])

    duplicate_uuids = sorted(value for value, count in Counter(uuids).items() if count > 1)
    if duplicate_uuids:
        raise ValidationError(f"{relative}: duplicate UUIDs: {', '.join(duplicate_uuids)}")

    duplicate_keys = sorted(value for value, count in Counter(entity_keys).items() if count > 1)
    if duplicate_keys:
        raise ValidationError(f"{relative}: duplicate item/discovery keys: {', '.join(duplicate_keys)}")

    text = path.read_text(encoding="utf-8-sig")
    referenced_macros = set(USER_MACRO_RE.findall(text))
    macros = template.get("macros") or []
    declared_macros = {
        str(macro.get("macro"))
        for macro in macros
        if isinstance(macro, dict) and isinstance(macro.get("macro"), str)
    }
    undeclared = sorted(referenced_macros - declared_macros)
    if undeclared:
        raise ValidationError(f"{relative}: undeclared user macros: {', '.join(undeclared)}")

    for macro in macros:
        if isinstance(macro, dict) and macro.get("type") == "SECRET_TEXT" and "value" in macro:
            raise ValidationError(f"{relative}: secret macro {macro.get('macro')} must not contain a value")

    template_name = template.get("template")
    for expression in expressions:
        for referenced_name in EXPRESSION_TEMPLATE_RE.findall(expression):
            if referenced_name != template_name:
                raise ValidationError(
                    f"{relative}: expression references {referenced_name!r}, expected {template_name!r}"
                )

    if require_ciberstorm_vendor:
        vendor = template.get("vendor")
        if (
            not isinstance(vendor, dict)
            or vendor.get("name") != "CiberStorm"
            or not re.fullmatch(r"\d+\.\d+\.\d+", str(vendor.get("version", "")))
        ):
            raise ValidationError(f"{relative}: unexpected vendor metadata: {vendor!r}")

    javascript_blocks = validate_javascript(path, data)
    print(
        f"OK   {relative}: {len(uuids)} UUIDs, {len(entity_keys)} keys, "
        f"{len(declared_macros)} macros, {javascript_blocks} JavaScript blocks"
    )
    return data


def find_discovery(template: dict[str, Any], key: str) -> dict[str, Any]:
    for rule in template.get("discovery_rules") or []:
        if isinstance(rule, dict) and rule.get("key") == key:
            return rule
    raise ValidationError(f"discovery rule {key!r} not found")


def find_macro(template: dict[str, Any], name: str) -> dict[str, Any]:
    for macro in template.get("macros") or []:
        if isinstance(macro, dict) and macro.get("macro") == name:
            return macro
    raise ValidationError(f"macro {name!r} not found")


def validate_http_variants(enabled_data: dict[str, Any], disabled_data: dict[str, Any]) -> None:
    enabled = copy.deepcopy(enabled_data)
    disabled = copy.deepcopy(disabled_data)
    enabled_template = get_template(enabled, HTTP_ENABLED)
    disabled_template = get_template(disabled, HTTP_DISABLED)

    enabled_rule = find_discovery(enabled_template, "veeam.sessions.discovery")
    disabled_rule = find_discovery(disabled_template, "veeam.sessions.discovery")
    if enabled_rule.get("status", "ENABLED") != "ENABLED":
        raise ValidationError(f"{HTTP_ENABLED.name}: sessions discovery must be enabled")
    if disabled_rule.get("status") != "DISABLED":
        raise ValidationError(f"{HTTP_DISABLED.name}: sessions discovery must be disabled")
    enabled_rule.pop("status", None)
    disabled_rule.pop("status", None)

    enabled_macro = find_macro(enabled_template, "{$VEEAM.SESSIONS.COLLECT}")
    disabled_macro = find_macro(disabled_template, "{$VEEAM.SESSIONS.COLLECT}")
    if str(enabled_macro.get("value")) != "1" or str(disabled_macro.get("value")) != "0":
        raise ValidationError("HTTP session collection macros must be 1 (enabled) and 0 (disabled)")
    disabled_macro["value"] = enabled_macro["value"]

    if enabled != disabled:
        raise ValidationError("HTTP variants differ in fields other than session discovery status and collection macro")
    print("OK   HTTP variants differ only in session discovery/collection policy")


def validate_session_collection_behavior(
    path: Path, data: dict[str, Any], expected_session_requests: int
) -> None:
    node = shutil.which("node")
    if node is None:
        print(f"WARN {path.relative_to(ROOT)}: Node.js unavailable; session behavior check skipped")
        return

    template = get_template(data, path)
    source = None
    for item in template.get("items") or []:
        if isinstance(item, dict) and item.get("key") == "veeam.get.metrics":
            source = item.get("params")
            break
    if not isinstance(source, str):
        raise ValidationError(f"{path.relative_to(ROOT)}: veeam.get.metrics script not found")

    collect_value = find_macro(template, "{$VEEAM.SESSIONS.COLLECT}").get("value")
    parameters = {
        "api_endpoint": "https://example.invalid/",
        "api_version": "auto",
        "collect_sessions": str(collect_value),
        "created_after": "7",
        "http_proxy": "",
        "password": "test-only",
        "user": "test-only",
    }
    harness = f"""
const requests = [];
class HttpRequest {{
  constructor() {{ this.status = 200; }}
  setProxy() {{}}
  addHeader() {{}}
  get(url) {{
    requests.push(url);
    if (url.includes('/api/v1/serverTime')) return '{{}}';
    if (url.includes('/api/v1/serverInfo') || url.includes('/api/v1/license')) return '{{}}';
    return '{{"data":[],"pagination":{{"total":0,"count":0}}}}';
  }}
  post(url) {{ requests.push(url); return '{{"access_token":"test-only"}}'; }}
  getStatus() {{ return this.status; }}
}}
const Zabbix = {{ log() {{}} }};
const run = new Function('value', 'HttpRequest', 'Zabbix', {json.dumps(source)});
const result = JSON.parse(run({json.dumps(json.dumps(parameters))}, HttpRequest, Zabbix));
if (result.error) throw new Error(result.error);
const sessionRequests = requests.filter(url => url.includes('/api/v1/sessions?')).length;
process.stdout.write(String(sessionRequests));
"""
    result = subprocess.run(
        [node, "-"], input=harness, text=True, capture_output=True, check=False
    )
    if result.returncode:
        raise ValidationError(
            f"{path.relative_to(ROOT)}: session behavior test failed: {result.stderr.strip()}"
        )
    actual = int(result.stdout.strip())
    if actual != expected_session_requests:
        raise ValidationError(
            f"{path.relative_to(ROOT)}: expected {expected_session_requests} session requests, got {actual}"
        )
    print(f"OK   {path.relative_to(ROOT)}: session API requests = {actual}")


def validate_upstream_hash() -> None:
    digest = hashlib.sha256(UPSTREAM_FILE.read_bytes()).hexdigest()
    if digest != EXPECTED_UPSTREAM_SHA256:
        raise ValidationError(
            f"{UPSTREAM_FILE.relative_to(ROOT)} changed: expected {EXPECTED_UPSTREAM_SHA256}, got {digest}"
        )
    print(f"OK   {UPSTREAM_FILE.relative_to(ROOT)}: upstream SHA-256 verified")


def main() -> int:
    try:
        paths = sorted(TEMPLATE_DIR.glob("*.yaml"))
        if not paths:
            raise ValidationError("no templates found")

        parsed = {path: validate_template_file(path, require_ciberstorm_vendor=True) for path in paths}
        validate_template_file(UPSTREAM_FILE, require_ciberstorm_vendor=False)
        validate_http_variants(parsed[HTTP_ENABLED], parsed[HTTP_DISABLED])
        validate_session_collection_behavior(HTTP_ENABLED, parsed[HTTP_ENABLED], 1)
        validate_session_collection_behavior(HTTP_DISABLED, parsed[HTTP_DISABLED], 0)
        validate_upstream_hash()
        validate_template_file(ROOT / "Windows-IIS-CVEs" / "templates" / "Zabbix_IIS_CVEs_2026-12_Standalone_v2.yaml", require_ciberstorm_vendor=False)
    except (OSError, ValidationError) as error:
        print(f"ERROR: {error}", file=sys.stderr)
        return 1

    print("All static template validations passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
