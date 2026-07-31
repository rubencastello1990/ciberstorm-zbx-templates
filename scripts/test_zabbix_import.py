#!/usr/bin/env python3
"""Import all repository templates into a disposable Zabbix 7.4 instance."""

from __future__ import annotations

import argparse
import json
import sys
import time
import urllib.error
import urllib.request
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import yaml


ROOT = Path(__file__).resolve().parents[1]
TEMPLATE_GLOB = "templates/template_*/*/template_*.yaml"
EXPECTED_ZABBIX_MAJOR = "7.4"
DEFAULT_TIMEOUT = 300
GROUP_UUID = "e960332b3f6c46a1956486d4f3f99fce"


IMPORT_RULES = {
    "template_groups": {"createMissing": True, "updateExisting": True},
    "templates": {"createMissing": True, "updateExisting": True},
    "templateLinkage": {"createMissing": True, "deleteMissing": False},
    "items": {
        "createMissing": True,
        "updateExisting": True,
        "deleteMissing": False,
    },
    "discoveryRules": {
        "createMissing": True,
        "updateExisting": True,
        "deleteMissing": False,
    },
    "triggers": {
        "createMissing": True,
        "updateExisting": True,
        "deleteMissing": False,
    },
    "graphs": {
        "createMissing": True,
        "updateExisting": True,
        "deleteMissing": False,
    },
    "httptests": {
        "createMissing": True,
        "updateExisting": True,
        "deleteMissing": False,
    },
    "templateDashboards": {
        "createMissing": True,
        "updateExisting": True,
        "deleteMissing": False,
    },
    "valueMaps": {
        "createMissing": True,
        "updateExisting": True,
        "deleteMissing": False,
    },
}


class ApiError(RuntimeError):
    """Raised when Zabbix returns a JSON-RPC or transport error."""


class ZabbixApi:
    def __init__(self, endpoint: str) -> None:
        self.endpoint = endpoint
        self.auth: str | None = None
        self.request_id = 0

    def call(
        self,
        method: str,
        params: dict[str, Any] | list[Any],
        *,
        authenticated: bool = True,
    ) -> Any:
        self.request_id += 1
        payload: dict[str, Any] = {
            "jsonrpc": "2.0",
            "method": method,
            "params": params,
            "id": self.request_id,
        }
        if authenticated:
            if not self.auth:
                raise ApiError(f"{method} requires authentication")
            payload["auth"] = self.auth

        request = urllib.request.Request(
            self.endpoint,
            data=json.dumps(payload).encode("utf-8"),
            headers={"Content-Type": "application/json-rpc"},
            method="POST",
        )
        try:
            with urllib.request.urlopen(request, timeout=15) as response:
                raw = response.read().decode("utf-8")
        except (OSError, urllib.error.URLError) as exc:
            raise ApiError(f"{method} transport failure: {exc}") from exc

        try:
            decoded = json.loads(raw)
        except json.JSONDecodeError as exc:
            raise ApiError(f"{method} returned invalid JSON: {raw[:500]!r}") from exc
        if "error" in decoded:
            error = decoded["error"]
            raise ApiError(
                f"{method} failed: code={error.get('code')} "
                f"message={error.get('message')!r} data={error.get('data')!r}"
            )
        if "result" not in decoded:
            raise ApiError(f"{method} returned no result: {decoded!r}")
        return decoded["result"]

    def wait_and_login(
        self,
        username: str,
        password: str,
        timeout: int,
    ) -> str:
        deadline = time.monotonic() + timeout
        last_error: Exception | None = None
        while time.monotonic() < deadline:
            try:
                version = str(
                    self.call("apiinfo.version", {}, authenticated=False)
                )
                token = self.call(
                    "user.login",
                    {"username": username, "password": password},
                    authenticated=False,
                )
                self.auth = str(token)
                return version
            except ApiError as exc:
                last_error = exc
                time.sleep(3)
        raise ApiError(
            f"Zabbix API did not become ready within {timeout}s; last error: {last_error}"
        )

    def logout(self) -> None:
        if self.auth:
            try:
                self.call("user.logout", [])
            finally:
                self.auth = None


@dataclass(frozen=True)
class TemplateExpectation:
    path: Path
    source: str
    host: str
    uuid: str
    vendor_name: str
    vendor_version: str
    group_name: str
    group_uuid: str
    item_count: int
    discovery_rule_count: int


def load_expectations() -> list[TemplateExpectation]:
    expectations: list[TemplateExpectation] = []
    paths = sorted(ROOT.glob(TEMPLATE_GLOB))
    if not paths:
        raise ApiError(f"No templates matched {TEMPLATE_GLOB}")

    for path in paths:
        source = path.read_text(encoding="utf-8")
        document = yaml.safe_load(source)
        export = document["zabbix_export"]
        if str(export["version"]) != EXPECTED_ZABBIX_MAJOR:
            raise ApiError(
                f"{path.relative_to(ROOT)} does not target Zabbix "
                f"{EXPECTED_ZABBIX_MAJOR}"
            )
        if len(export["templates"]) != 1 or len(export["template_groups"]) != 1:
            raise ApiError(
                f"{path.relative_to(ROOT)} must contain one template and one group"
            )
        template = export["templates"][0]
        group = export["template_groups"][0]
        vendor = template["vendor"]
        expectations.append(
            TemplateExpectation(
                path=path,
                source=source,
                host=template["template"],
                uuid=template["uuid"],
                vendor_name=vendor["name"],
                vendor_version=str(vendor["version"]),
                group_name=group["name"],
                group_uuid=group["uuid"],
                item_count=len(template.get("items", [])),
                discovery_rule_count=len(template.get("discovery_rules", [])),
            )
        )
    return expectations


def import_templates(
    api: ZabbixApi,
    expectations: list[TemplateExpectation],
) -> None:
    # Import twice to prove both first-time creation and idempotent update behavior.
    for pass_number in (1, 2):
        for expected in expectations:
            result = api.call(
                "configuration.import",
                {
                    "format": "yaml",
                    "rules": IMPORT_RULES,
                    "source": expected.source,
                },
            )
            if result is not True:
                raise ApiError(
                    f"Import pass {pass_number} returned {result!r} for "
                    f"{expected.path.relative_to(ROOT)}"
                )
            print(
                f"Import pass {pass_number}: OK "
                f"{expected.path.relative_to(ROOT)}"
            )


def verify_import(
    api: ZabbixApi,
    expectations: list[TemplateExpectation],
) -> None:
    expected_by_host = {expected.host: expected for expected in expectations}
    templates = api.call(
        "template.get",
        {
            "output": [
                "templateid",
                "host",
                "name",
                "uuid",
                "vendor_name",
                "vendor_version",
            ],
            "selectTemplateGroups": ["name", "uuid"],
            "filter": {"host": sorted(expected_by_host)},
        },
    )
    if len(templates) != len(expectations):
        raise ApiError(
            f"Expected {len(expectations)} imported templates, got {len(templates)}: "
            f"{templates!r}"
        )

    for template in templates:
        host = template["host"]
        expected = expected_by_host.get(host)
        if not expected:
            raise ApiError(f"Unexpected imported template {host!r}")
        actual_metadata = (
            template.get("uuid"),
            template.get("vendor_name"),
            template.get("vendor_version"),
        )
        expected_metadata = (
            expected.uuid,
            expected.vendor_name,
            expected.vendor_version,
        )
        if actual_metadata != expected_metadata:
            raise ApiError(
                f"Metadata mismatch for {host}: expected {expected_metadata!r}, "
                f"got {actual_metadata!r}"
            )
        groups = template.get("templategroups", [])
        group_identity = {
            (group.get("name"), group.get("uuid")) for group in groups
        }
        expected_group_identity = {(expected.group_name, expected.group_uuid)}
        if group_identity != expected_group_identity:
            raise ApiError(
                f"Template group mismatch for {host}: {groups!r}"
            )

        template_id = template["templateid"]
        item_count = int(
            api.call(
                "item.get",
                {"countOutput": True, "templateids": [template_id]},
            )
        )
        discovery_rule_count = int(
            api.call(
                "discoveryrule.get",
                {"countOutput": True, "templateids": [template_id]},
            )
        )
        if item_count != expected.item_count:
            raise ApiError(
                f"Item count mismatch for {host}: expected {expected.item_count}, "
                f"got {item_count}"
            )
        if discovery_rule_count != expected.discovery_rule_count:
            raise ApiError(
                f"Discovery-rule count mismatch for {host}: expected "
                f"{expected.discovery_rule_count}, got {discovery_rule_count}"
            )
        print(
            f"Verified {host}: items={item_count}, "
            f"discovery_rules={discovery_rule_count}"
        )

    group_names = {expected.group_name for expected in expectations}
    groups = api.call(
        "templategroup.get",
        {
            "output": ["groupid", "name", "uuid"],
            "filter": {"name": sorted(group_names)},
        },
    )
    if len(groups) != 1:
        raise ApiError(f"Expected one shared template group, got {groups!r}")
    if groups[0].get("uuid") != GROUP_UUID:
        raise ApiError(
            f"Shared template-group UUID mismatch: expected {GROUP_UUID}, "
            f"got {groups[0].get('uuid')!r}"
        )
    print(f"Verified shared group {groups[0]['name']}: {groups[0]['uuid']}")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--url",
        default="http://127.0.0.1:8080/api_jsonrpc.php",
        help="Zabbix JSON-RPC endpoint",
    )
    parser.add_argument("--username", default="Admin")
    parser.add_argument("--password", default="zabbix")
    parser.add_argument("--timeout", type=int, default=DEFAULT_TIMEOUT)
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    api = ZabbixApi(args.url)
    try:
        expectations = load_expectations()
        version = api.wait_and_login(args.username, args.password, args.timeout)
        if not version.startswith(f"{EXPECTED_ZABBIX_MAJOR}."):
            raise ApiError(
                f"Expected Zabbix {EXPECTED_ZABBIX_MAJOR}.x, got {version}"
            )
        print(f"Connected to Zabbix {version}")
        import_templates(api, expectations)
        verify_import(api, expectations)
    except (ApiError, KeyError, OSError, TypeError, yaml.YAMLError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1
    finally:
        try:
            api.logout()
        except ApiError as exc:
            print(f"WARNING: logout failed: {exc}", file=sys.stderr)
    print("Zabbix 7.4 semantic import test passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
