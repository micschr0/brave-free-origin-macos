#!/usr/bin/env python3
"""Offline comparison of an exported Brave policy report and a generated profile.
Requires Python 3 (optional; installing the profile itself does not)."""
import argparse
import json
import plistlib
import sys
from pathlib import Path


def expected_policies(path):
    with path.open("rb") as f:
        profile = plistlib.load(f)
    payloads = profile["PayloadContent"]
    if len(payloads) != 1 or payloads[0]["PayloadType"] != "com.apple.ManagedClient.preferences":
        raise ValueError("not a supported single-payload profile")
    return payloads[0]["PayloadContent"]["com.brave.Browser"]["Forced"][0]["mcx_preference_settings"]


def audit(expected, report):
    # Chromium export schema; fail closed if an unfamiliar schema is encountered.
    actual = report.get("chromePolicies")
    if not isinstance(actual, dict):
        raise ValueError("unrecognized report schema: expected chromePolicies object")
    failed = []
    for key, value in sorted(expected.items()):
        entry = actual.get(key)
        reason = None
        if not isinstance(entry, dict):
            reason = "missing"
        elif any(entry.get(k) for k in ("error", "warning", "ignored", "deprecated", "conflicts", "superseded", "unknown", "info")):
            reason = "policy warning/error/conflict; inspect locally"
        elif "status" in entry and str(entry["status"]).lower() != "ok":
            reason = "non-OK policy status"
        elif entry.get("level") != "mandatory" or entry.get("source") != "platform":
            reason = "not a mandatory platform policy"
        elif type(entry.get("value")) is not type(value) or entry["value"] != value:
            reason = "value/type mismatch"
        if reason:
            failed.append((key, reason))
    return failed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("profile", type=Path)
    parser.add_argument("export", type=Path)
    args = parser.parse_args()
    try:
        expected = expected_policies(args.profile)
        if not expected:
            raise ValueError("empty expected policy set")
        with args.export.open(encoding="utf-8-sig") as f:
            report = json.load(f)
        failures = audit(expected, report)
    except (OSError, ValueError, KeyError, TypeError, IndexError, AttributeError, plistlib.InvalidFileException) as e:
        print(f"Audit could not run: {type(e).__name__}", file=sys.stderr)
        return 2
    for name, reason in failures:
        print(f"FAIL {name}: {reason}")
    print(f"{len(expected)-len(failures)}/{len(expected)} expected policies matched.")
    print("This checks the export only, not live settings, network traffic or other policies.")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
