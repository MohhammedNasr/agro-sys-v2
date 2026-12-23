"""Flag changed employee-facing code, including visual changes a tap test can miss."""
import argparse
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
BASELINE = HERE / "reviewed.json"
# Shared components conservatively include every lesson. Keep each manual
# review explicit, even if a file changed only in a non-visual way.
GROUPS = {
    "inventory": ("manager-.*|entry-.*|inventory|warehouse|ask",
                  ("catalog*", "inventory*", "asset_inbox", "paging")),
    "installations": ("open-contract|pivot|bulk|date|inspection|foe|coico|followup|reports|matrix",
                      ("installation*",)),
    "finance": ("finance|periods|purchase|journal|customer|supplier|bank|asset|warehouse|inventory|ask",
                ("finance*", "ap_fx", "account_numbers", "cash_management", "repairs")),
    "organization": ("company|employees|permissions|contracts|open-contract",
                     ("contracts", "organization", "contract_register")),
    "projects": ("project|contracts", ("project*",)),
    "site": ("workers|caravans|devices|attendance", ("caravan*", "site_workforce")),
    "login": ("login", ("sign_in", "password_field")),
    "help": ("ask|manager-.*|entry-.*|inventory", ("guide_*", "tutorial*", "assistant_panel",
                                                "workflow_assistant", "help_*")),
}


def group(path):
    for name, (_, patterns) in GROUPS.items():
        if any(path.match(p + ".*") for p in patterns):
            return name
    return "shared"


def fingerprints():
    paths = subprocess.check_output(
        ["git", "ls-files", "-z", "--", "lib", "assets/fonts", "pubspec.yaml",
         "test/support/record_tutorials.dart", "tool/tutorials/render.m", "api/tutorials.js"],
        cwd=ROOT,
    ).decode().split("\0")
    digests = {}
    for relative in sorted(filter(None, paths)):
        path = ROOT / relative
        if not path.is_file():
            continue
        digest = digests.setdefault(group(path), hashlib.sha256())
        digest.update(relative.encode() + b"\0")
        digest.update(hashlib.sha256(path.read_bytes()).digest())
    return {key: h.hexdigest() for key, h in sorted(digests.items())}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--reviewed", nargs="+", choices=[*GROUPS, "shared"],
                        help="Acknowledge only groups whose guide and films were checked")
    parser.add_argument("--record", action="store_true", help="Re-record affected flows on macOS")
    args = parser.parse_args()
    old = json.loads(BASELINE.read_text()) if BASELINE.exists() else {}
    now = fingerprints()
    if args.reviewed:
        for key in args.reviewed:
            if key in now:
                old[key] = now[key]
            else:
                old.pop(key, None)
        BASELINE.write_text(json.dumps(old, indent=2, sort_keys=True) + "\n")
    changed = sorted(k for k in old.keys() | now.keys() if old.get(k) != now.get(k))
    if not changed:
        print("All screen groups match the reviewed Help baseline.")
        return 0
    pattern = ".*" if "shared" in changed else "|".join(
        dict.fromkeys(term for k in changed for term in GROUPS[k][0].split("|"))
    )
    print("Review videos, Help, and Ask AgroNova for: " + ", ".join(changed))
    print("Affected recording filter: " + pattern)
    if args.record:
        if not os.environ.get("TUTORIAL_DIR"):
            parser.error("Set TUTORIAL_DIR to a fresh private recording directory")
        subprocess.run([sys.executable, HERE / "produce.py", pattern], check=True, cwd=ROOT)
        print("Review the clips before publishing and acknowledging the groups.")
        return 0
    return 1


if __name__ == "__main__":
    sys.exit(main())
