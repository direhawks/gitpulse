"""Remove only superseded GitPulse updater assets after verified publication."""
import json
import os
import re
import subprocess
import sys


def plan(releases, current):
    packages = []
    for release in releases:
        tag = release["tag_name"]
        if release["draft"] or release["prerelease"] or not re.fullmatch(r"v\d+\.\d+(?:\.\d+)?", tag):
            continue
        for asset in release["assets"]:
            if asset["name"] == f"GitPulse-{tag[1:]}.zip" and asset["state"] == "uploaded" and asset["size"] > 0:
                packages.append((release["published_at"], release["id"], tag, asset["id"]))
    packages.sort(reverse=True)
    if not packages or packages[0][2] != current:
        raise RuntimeError("Newest package differs from verified release")
    return packages


def api(path, *args):
    return subprocess.check_output(["gh", "api", "repos/direhawks/gitpulse/releases" + path, *args])


def inventory():
    return [release for page in json.loads(api("?per_page=100", "--paginate", "--slurp")) for release in page]


def main(current):
    if os.environ["GITHUB_REPOSITORY"] != "direhawks/gitpulse":
        raise RuntimeError("Unexpected repository")
    before = inventory()
    packages = plan(before, current)
    for _, _, tag, asset_id in packages[2:]:
        print("Removing updater ZIP only", tag)
        api(f"/assets/{asset_id}", "--method", "DELETE")
    after = inventory()
    history = {r["id"]: (r["tag_name"], r["name"], r["body"]) for r in after}
    if plan(after, current) != packages[:2] or any(
        history.get(r["id"]) != (r["tag_name"], r["name"], r["body"]) for r in before
    ):
        raise RuntimeError("Release history or retention check failed")
    print("Verified history and retained ZIPs:", [row[2] for row in packages[:2]])


if __name__ == "__main__":
    main(sys.argv[1])
