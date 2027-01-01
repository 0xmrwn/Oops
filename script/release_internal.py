#!/usr/bin/env python3
"""Install main as the Oops on this Mac: a Release build, signed with Developer ID, that nobody else is offered.

It replaces /Applications/Oops.app under the same identifier, so it keeps that copy's settings, sign-ins and
permissions. Its build number sits between two public ones (9.22: 22 commits after build 9), so Sparkle offers it
the next public release and never the one it is ahead of. The app it replaces is kept for --rollback. Nothing is
tagged, notarized or published. Stdout is JSON; progress goes to stderr. Exit codes: 0 success, 1 failure, 2 usage.
"""

import argparse
import json
import os
import plistlib
import re
import shutil
import signal
import subprocess
import tempfile
import time
import xml.etree.ElementTree as ElementTree
from pathlib import Path

from release import ROOT, build, check_artifact, run
from release_appcast import SPARKLE
from release_bundle import BUNDLE_ID, FEED_URL

INSTALLED = Path("/Applications/Oops.app")
# The replaced app, zipped: an unpacked second copy could be the one Launch Services opens.
PREVIOUS = Path.home() / "Library/Application Support/oops/Previous"


def published(feed):
    """The version and build number the public feed offers."""
    try:
        item = ElementTree.fromstring(feed).find("./channel/item")
    except ElementTree.ParseError as error:
        raise ValueError(f"the public feed is not valid XML: {error}") from error
    if item is None:
        raise ValueError("the public feed offers no release")
    version, number = (item.findtext(SPARKLE + name) for name in ("shortVersionString", "version"))
    if not version or not re.fullmatch(r"[1-9][0-9]*", number or ""):
        raise ValueError("the public feed names no version and whole build number")
    return version, number


def next_version(changelog):
    """The version CHANGELOG.md's newest heading names, released or not."""
    match = re.search(r"^## ([0-9]+\.[0-9]+\.[0-9]+)\b", changelog, re.M)
    if not match:
        raise ValueError("CHANGELOG.md names no version")
    return match.group(1)


def developer_id(identities):
    """The fingerprint of the one Developer ID Application certificate in `security find-identity`'s listing."""
    found = set(re.findall(r'\b([0-9A-F]{40}) "Developer ID Application:', identities))
    if len(found) != 1:
        raise ValueError(f"expected one Developer ID Application certificate in the Keychain, found {len(found)}")
    return found.pop()


def main_inputs():
    """What to build from a clean checkout of the newest main: version, build number and signing identity."""
    run(["git", "fetch", "--quiet", "--tags", "origin", "main"])
    head, main = (run(["git", "rev-parse", name], capture=True).strip() for name in ("HEAD", "origin/main"))
    if head != main or run(["git", "status", "--porcelain"], capture=True).strip():
        raise ValueError("internal builds come from a clean, up-to-date main: git switch main && git pull")
    version, number = published(
        run(["curl", "--fail", "--silent", "--show-error", "--location", FEED_URL], capture=True)
    )
    ahead = int(run(["git", "rev-list", "--count", f"v{version}..HEAD"], capture=True))
    if not ahead:
        raise ValueError(f"main is Oops {version}, already released: install it from its update")
    identity = developer_id(run(["security", "find-identity", "-v", "-p", "codesigning"], capture=True))
    return next_version((ROOT / "CHANGELOG.md").read_text()), f"{number}.{ahead}", identity


def built(version, number, identity):
    """The Release artifact, reusing one an interrupted install left behind."""
    args = argparse.Namespace(
        command="build",
        dry_run=False,
        from_tag=False,
        version=version,
        build_number=number,
        jobs=4,
        signing_identity=identity,
    )
    artifact = ROOT / "dist/release" / f"oops-{version}-{number}"
    if artifact.exists():
        check_artifact(artifact, run)
    else:
        build(args, internal=True)
    return artifact


def describe(app):
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    if info["CFBundleIdentifier"] != BUNDLE_ID:
        raise ValueError(f"{app} is not Oops: {info['CFBundleIdentifier']}")
    return {"version": info["CFBundleShortVersionString"], "build_number": info["CFBundleVersion"]}


def check_replacement(app, installed):
    """An intact app that macOS takes for the installed one, so Accessibility and the Keychain still trust it."""
    command = ["codesign", "--verify", "--deep", "--strict"]
    if installed.exists():
        requirement = run(["codesign", "-d", "-r-", str(installed)], capture=True)
        match = re.search(r"^designated => (.+)$", requirement, re.M)
        if not match:
            raise ValueError(f"{installed} has no signature to match")
        command += ["-R", "=" + match.group(1)]
    run(command + [str(app)])


def copies(listing):
    """The apps in a `ps` listing that are this Oops, by pid. The update test's copy runs under its own identifier."""
    found = {}
    for line in listing.splitlines():
        pid, _, executable = line.strip().partition(" ")
        if not executable.endswith(".app/Contents/MacOS/oops"):
            continue
        app = Path(executable).parents[2]
        try:
            describe(app)
        except (ValueError, OSError):
            continue
        found[int(pid)] = app
    return found


def running():
    """This user's running copies, wherever they are: two would answer the same shortcuts."""
    return copies(run(["ps", "-x", "-U", str(os.getuid()), "-o", "pid=,comm="], capture=True))


def quit_oops(seconds=10):
    for pid in running():
        os.kill(pid, signal.SIGTERM)
    deadline = time.monotonic() + seconds
    while running():
        if time.monotonic() > deadline:
            raise ValueError(f"Oops is still running after {seconds}s; quit it and try again")
        time.sleep(0.1)


def swap(app, installed, previous):
    """Puts a copy of `app` at `installed` and keeps the app it replaces as the one zip in `previous`.
    Everything slow or likely to fail comes before Oops quits; a failed swap puts the old app back."""
    with tempfile.TemporaryDirectory(prefix=".oops-", dir=installed.parent) as directory:
        stage = Path(directory)
        new, old = stage / "new.app", stage / "old.app"
        run(["ditto", str(app), str(new)])
        check_replacement(new, installed)
        kept = None
        # The same build again replaces nothing worth keeping over what is already there.
        if installed.exists() and describe(installed) != describe(new):
            replaced = describe(installed)
            previous.mkdir(parents=True, exist_ok=True)
            kept = previous / f"Oops-{replaced['version']}-{replaced['build_number']}.zip"
            run(["ditto", "-c", "-k", "--keepParent", str(installed), str(stage / "old.zip")])
            shutil.move(str(stage / "old.zip"), str(kept))
        try:
            quit_oops()
            if installed.exists():
                installed.rename(old)
            try:
                new.rename(installed)
            except OSError:
                if old.exists():
                    old.rename(installed)
                raise
        except (ValueError, OSError):
            # Still installed, so there is nothing to roll back to.
            if kept:
                kept.unlink()
            raise
    for archive in previous.glob("Oops-*.zip") if kept else ():
        if archive != kept:
            archive.unlink()


def launch(app, seconds=10):
    run(["open", str(app)])
    deadline = time.monotonic() + seconds
    while app not in running().values():
        if time.monotonic() > deadline:
            raise ValueError(f"{app} did not start")
        time.sleep(0.1)


def install(dry_run):
    version, number, identity = main_inputs()
    result = {"version": version, "build_number": number, "replaces": None}
    if INSTALLED.exists():
        result["replaces"] = describe(INSTALLED)
    if dry_run:
        return result
    artifact = built(version, number, identity)
    swap(artifact / "Oops.app", INSTALLED, PREVIOUS)
    launch(INSTALLED)
    shutil.rmtree(artifact)
    return result


def roll_back(dry_run):
    archives = list(PREVIOUS.glob("Oops-*.zip"))
    if len(archives) != 1:
        raise ValueError(f"expected one previous Oops in {PREVIOUS}, found {len(archives)}")
    if dry_run:
        return {"restores": archives[0].name}
    with tempfile.TemporaryDirectory(prefix="oops-rollback-") as directory:
        run(["ditto", "-x", "-k", str(archives[0]), directory])
        app = Path(directory) / "Oops.app"
        result = describe(app) | {"replaces": describe(INSTALLED) if INSTALLED.exists() else None}
        swap(app, INSTALLED, PREVIOUS)
    launch(INSTALLED)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--rollback", action="store_true", help="Put the replaced app back, keeping this one in turn")
    parser.add_argument("--dry-run", action="store_true", help="Say what would be installed; change nothing")
    args = parser.parse_args()
    try:
        result = roll_back(args.dry_run) if args.rollback else install(args.dry_run)
        print(json.dumps({"ok": True, "data": result}, indent=2))
    except (ValueError, OSError, KeyError, subprocess.SubprocessError) as error:
        print(json.dumps({"ok": False, "error": str(error)}))
        parser.exit(1)


if __name__ == "__main__":
    main()
