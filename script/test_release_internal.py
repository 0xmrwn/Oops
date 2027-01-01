"""Internal builds: what they are numbered, and how one replaces the installed app and is rolled back.
Works on fake bundles in temporary folders; no Keychain, network, compiler or running app."""

import plistlib
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import release_internal
from release_bundle import BUNDLE_ID, validate_version
from release_internal import copies, developer_id, next_version, published, roll_back, swap

FEED = """<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item>
<sparkle:version>{build}</sparkle:version><sparkle:shortVersionString>0.4.0</sparkle:shortVersionString>
</item></channel></rss>"""


def bundle(path, version, number, identifier=BUNDLE_ID):
    (path / "Contents").mkdir(parents=True)
    info = {
        "CFBundleIdentifier": identifier,
        "CFBundleShortVersionString": version,
        "CFBundleVersion": number,
    }
    (path / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
    return path


class InternalNumberTests(unittest.TestCase):
    def test_only_an_internal_build_has_a_number_between_two_published_ones(self):
        validate_version("0.4.1", "9.22", internal=True)
        for number in ("9", "9.0", "0.1", "9.01", "9.2.1", "9.x"):
            with self.subTest(number=number), self.assertRaises(ValueError):
                validate_version("0.4.1", number, internal=True)
        # Notarizing and publishing check without `internal`, so they refuse one.
        with self.assertRaises(ValueError):
            validate_version("0.4.1", "9.22")

    def test_the_public_feed_gives_the_build_to_follow(self):
        self.assertEqual(published(FEED.format(build="9")), ("0.4.0", "9"))
        for build in ("", "9.22"):
            with self.subTest(build=build), self.assertRaises(ValueError):
                published(FEED.format(build=build))
        for feed in ("<html>Not found", "<rss><channel/></rss>"):
            with self.subTest(feed=feed), self.assertRaises(ValueError):
                published(feed)

    def test_the_version_is_the_changelogs_newest(self):
        self.assertEqual(next_version("# Changelog\n\n`## X.Y.Z`\n\n## 0.4.1 (unreleased)\n\n## 0.4.0\n"), "0.4.1")
        with self.assertRaises(ValueError):
            next_version("# Changelog\n")

    def test_signing_needs_exactly_one_developer_id(self):
        line = '  1) {} "{}: Someone (TEAM)"\n'
        development = line.format("A" * 40, "Apple Development")
        distribution = line.format("B" * 40, "Developer ID Application")
        self.assertEqual(developer_id(development + distribution), "B" * 40)
        for listing in (development, distribution + line.format("C" * 40, "Developer ID Application")):
            with self.subTest(listing=listing), self.assertRaises(ValueError):
                developer_id(listing)


class InternalInstallTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.applications = self.root / "Applications"
        self.installed = bundle(self.applications / "Oops.app", "0.4.0", "9")
        self.previous = self.root / "Previous"
        for name, value in {
            "INSTALLED": self.installed,
            "PREVIOUS": self.previous,
            "quit_oops": lambda: None,
            "launch": lambda app: None,
            "check_replacement": lambda app, installed: None,
        }.items():
            patcher = patch.object(release_internal, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)

    def number(self):
        return release_internal.describe(self.installed)["build_number"]

    def kept(self):
        return [archive.name for archive in self.previous.glob("*")]

    def put(self, number):
        swap(bundle(self.root / number / "Oops.app", "0.4.1", number), self.installed, self.previous)

    def test_the_replaced_app_is_kept_and_rolling_back_trades_places(self):
        self.put("9.22")
        self.assertEqual((self.number(), self.kept()), ("9.22", ["Oops-0.4.0-9.zip"]))
        roll_back(False)
        self.assertEqual((self.number(), self.kept()), ("9", ["Oops-0.4.1-9.22.zip"]))
        roll_back(False)
        self.assertEqual((self.number(), self.kept()), ("9.22", ["Oops-0.4.0-9.zip"]))
        self.assertEqual([path.name for path in self.applications.iterdir()], ["Oops.app"])

    def test_installing_the_same_build_again_keeps_the_app_before_it(self):
        self.put("9.22")
        swap(self.root / "9.22/Oops.app", self.installed, self.previous)
        self.assertEqual(self.kept(), ["Oops-0.4.0-9.zip"])

    def test_a_refused_app_or_one_that_will_not_quit_leaves_the_installed_one(self):
        def refuse(*_):
            raise ValueError("refused")

        for name in ("check_replacement", "quit_oops"):
            with self.subTest(name=name), patch.object(release_internal, name, refuse):
                with self.assertRaises(ValueError):
                    swap(bundle(self.root / name / "Oops.app", "0.4.1", "9.22"), self.installed, self.previous)
                self.assertEqual((self.number(), self.kept()), ("9", []))

    def test_an_app_that_cannot_be_kept_is_not_replaced(self):
        self.previous.write_text("a file where the folder should be")
        with self.assertRaises(OSError):
            self.put("9.22")
        self.assertEqual(self.number(), "9")

    def test_only_copies_of_this_oops_are_quit(self):
        test_copy = bundle(self.root / "test/Oops.app", "0.1.0", "1", identifier=f"{BUNDLE_ID}.update-test")
        apps = {10: self.installed, 11: test_copy, 12: self.root / "gone/Oops.app"}
        listing = "".join(f"{pid:>5} {app}/Contents/MacOS/oops\n" for pid, app in apps.items())
        self.assertEqual(copies(listing + "   13 /usr/local/bin/oops\n"), {10: self.installed})

    def test_a_failed_swap_puts_the_old_app_back(self):
        rename = Path.rename

        def fail(path, target):
            if path.name == "new.app":
                raise OSError("no")
            return rename(path, target)

        with patch.object(Path, "rename", fail), self.assertRaises(OSError):
            self.put("9.22")
        self.assertEqual((self.number(), self.kept()), ("9", []))

    def test_another_app_is_never_replaced(self):
        other = bundle(self.applications / "Other.app", "1.0.0", "1", identifier="com.example.other")
        with self.assertRaises(ValueError):
            swap(bundle(self.root / "new/Oops.app", "0.4.1", "9.22"), other, self.previous)
        self.assertTrue(other.exists())


if __name__ == "__main__":
    unittest.main()
