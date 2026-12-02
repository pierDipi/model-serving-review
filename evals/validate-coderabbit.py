#!/usr/bin/env python3
"""Validate the bundled CodeRabbit configurations."""

from __future__ import annotations

import re
import sys
from pathlib import Path

try:
    import yaml
except ImportError:
    print("error: PyYAML is required to validate CodeRabbit configs", file=sys.stderr)
    raise SystemExit(2)


ROOT = Path(__file__).resolve().parents[1]
CODERABBIT_DIR = ROOT / "coderabbit"
EXPECTED_CONFIGS = {
    "opendatahub-io-kserve",
    "odh-model-controller",
    "models-as-a-service",
    "ai-gateway-controller",
    "ai-gateway-operator",
}
EXPECTED_MAAS_RULES = {
    "models-as-a-service": {
        "MAAS-010",
        "MAAS-020",
        "MAAS-030",
        "MAAS-040",
        "MAAS-050",
        "MAAS-060",
        "MAAS-070",
        "MAAS-080",
        "MAAS-090",
        "MAAS-100",
        "MAAS-110",
    },
    "ai-gateway-controller": {
        "MAAS-010",
        "MAAS-020",
        "MAAS-030",
        "MAAS-040",
        "MAAS-050",
        "MAAS-060",
        "MAAS-070",
        "MAAS-080",
        "MAAS-090",
        "MAAS-100",
        "MAAS-110",
    },
    "ai-gateway-operator": {
        "MAAS-020",
        "MAAS-030",
        "MAAS-060",
        "MAAS-070",
        "MAAS-080",
        "MAAS-090",
        "MAAS-100",
        "MAAS-110",
    },
}
EXPECTED_OBS_RULES = {"OBS-010", "OBS-020", "OBS-030", "OBS-040"}
CONFIDENTIAL_ISSUE = re.compile(r"\b(?:RHAI|RHOAIENG|INFERENG)-\d+\b")


def fail(message: str) -> None:
    raise AssertionError(message)


def validate_config(directory: Path) -> None:
    config_path = directory / ".coderabbit.yaml"
    if not config_path.is_file():
        fail(f"missing {config_path}")

    raw = config_path.read_text(encoding="utf-8")
    if CONFIDENTIAL_ISSUE.search(raw):
        fail(f"confidential issue identifier found in {config_path}")

    try:
        data = yaml.safe_load(raw)
    except yaml.YAMLError as exc:
        fail(f"invalid YAML in {config_path}: {exc}")

    if not isinstance(data, dict):
        fail(f"{config_path} must contain a YAML object")
    if data.get("language") != "en-US":
        fail(f"{config_path} must set language to en-US")

    reviews = data.get("reviews")
    if not isinstance(reviews, dict):
        fail(f"{config_path} must contain a reviews object")
    if reviews.get("profile") not in {"chill", "assertive"}:
        fail(f"{config_path} has an invalid reviews.profile")
    if reviews.get("request_changes_workflow") is not True:
        fail(f"{config_path} must enable request_changes_workflow")
    if not isinstance(reviews.get("path_filters"), list):
        fail(f"{config_path} must contain reviews.path_filters")

    path_instructions = reviews.get("path_instructions")
    if not isinstance(path_instructions, list) or not path_instructions:
        fail(f"{config_path} must contain path_instructions")
    paths: set[str] = set()
    for item in path_instructions:
        if not isinstance(item, dict):
            fail(f"{config_path} has a non-object path instruction")
        path = item.get("path")
        instructions = item.get("instructions")
        if not isinstance(path, str) or not path:
            fail(f"{config_path} has a path instruction without a path")
        if path in paths:
            fail(f"{config_path} duplicates path instruction {path}")
        paths.add(path)
        if not isinstance(instructions, str) or not instructions.strip():
            fail(f"{config_path} path {path} has no instructions")

    checks = reviews.get("pre_merge_checks")
    if not isinstance(checks, dict):
        fail(f"{config_path} must contain pre_merge_checks")
    custom_checks = checks.get("custom_checks")
    if not isinstance(custom_checks, list) or not custom_checks:
        fail(f"{config_path} must contain custom_checks")
    check_names: set[str] = set()
    for check in custom_checks:
        if not isinstance(check, dict):
            fail(f"{config_path} has a non-object custom check")
        name = check.get("name")
        instructions = check.get("instructions")
        if not isinstance(name, str) or not name:
            fail(f"{config_path} has a custom check without a name")
        if name in check_names:
            fail(f"{config_path} duplicates custom check {name}")
        check_names.add(name)
        if check.get("mode") not in {"warning", "error", "off"}:
            fail(f"{config_path} custom check {name} has an invalid mode")
        if not isinstance(instructions, str) or not instructions.strip():
            fail(f"{config_path} custom check {name} has no instructions")

    tools = reviews.get("tools")
    if not isinstance(tools, dict):
        fail(f"{config_path} must contain a tools object")
    ast_grep = tools.get("ast-grep")
    if not isinstance(ast_grep, dict) or ast_grep.get("essential_rules") is not True:
        fail(f"{config_path} must enable essential ast-grep rules")
    rule_dirs = ast_grep.get("rule_dirs")
    if not isinstance(rule_dirs, list) or not rule_dirs:
        fail(f"{config_path} must reference ast-grep rule directories")

    rule_ids: set[str] = set()
    for rule_dir_value in rule_dirs:
        if not isinstance(rule_dir_value, str):
            fail(f"{config_path} has a non-string ast-grep rule directory")
        rule_dir = directory / rule_dir_value
        if not rule_dir.is_dir():
            fail(f"{config_path} references missing rule directory {rule_dir}")
        for rule_path in sorted(rule_dir.glob("*.yml")):
            try:
                rule = yaml.safe_load(rule_path.read_text(encoding="utf-8"))
            except yaml.YAMLError as exc:
                fail(f"invalid YAML in {rule_path}: {exc}")
            if not isinstance(rule, dict):
                fail(f"{rule_path} must contain a YAML object")
            rule_id = rule.get("id")
            if not isinstance(rule_id, str) or not rule_id:
                fail(f"{rule_path} has no rule id")
            if rule_id in rule_ids:
                fail(f"{directory.name} duplicates ast-grep rule id {rule_id}")
            rule_ids.add(rule_id)
            if rule.get("language") != "go":
                fail(f"{rule_path} must declare language: go")
            if rule.get("severity") not in {"warning", "error"}:
                fail(f"{rule_path} has an invalid severity")
            for field in ("message", "rule"):
                if not rule.get(field):
                    fail(f"{rule_path} has no {field}")

    expected_rules = EXPECTED_MAAS_RULES.get(directory.name)
    if expected_rules:
        missing = expected_rules - set(re.findall(r"\bMAAS-\d{3}\b", raw))
        if missing:
            fail(f"{config_path} is missing rule IDs: {', '.join(sorted(missing))}")

    missing_obs = EXPECTED_OBS_RULES - set(re.findall(r"\bOBS-\d{3}\b", raw))
    if missing_obs:
        fail(f"{config_path} is missing rule IDs: {', '.join(sorted(missing_obs))}")


def main() -> int:
    directories = {
        path.parent.name for path in CODERABBIT_DIR.glob("*/.coderabbit.yaml")
    }
    if directories != EXPECTED_CONFIGS:
        fail(
            "unexpected CodeRabbit config set: "
            f"expected {sorted(EXPECTED_CONFIGS)}, found {sorted(directories)}"
        )

    for name in sorted(EXPECTED_CONFIGS):
        validate_config(CODERABBIT_DIR / name)

    print("PASS: all CodeRabbit configs and ast-grep rules are valid")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        raise SystemExit(1)
