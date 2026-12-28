import plistlib
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "brave-macos-policy.sh"
sys.path.insert(0, str(ROOT))
from audit import audit, expected_policies


def run(*args):
    return subprocess.run(["bash", str(SCRIPT), *args], capture_output=True)


def decode(result):
    assert result.returncode == 0, result.stderr
    profile = plistlib.loads(result.stdout)
    payload = profile["PayloadContent"][0]
    policies = payload["PayloadContent"]["com.brave.Browser"]["Forced"][0]["mcx_preference_settings"]
    return profile, policies


class ProfileTests(unittest.TestCase):
    def test_baseline(self):
        profile, policies = decode(run())
        self.assertFalse(profile["PayloadRemovalDisallowed"])
        self.assertFalse(policies["BraveP3AEnabled"])
        self.assertFalse(policies["BraveStatsPingEnabled"])
        self.assertTrue(policies["HardwareAccelerationModeEnabled"])
        for key in ("ChromeVariations", "DiskCacheSize", "BatterySaverModeAvailability",
                    "HighEfficiencyModeEnabled", "DefaultBraveAdblockSetting",
                    "DnsOverHttpsMode", "SafeBrowsingProtectionLevel",
                    "SafeBrowsingDeepScanningEnabled", "PasswordLeakDetectionEnabled",
                    "PasswordManagerEnabled", "QuicAllowed"):
            self.assertNotIn(key, policies)

    def test_options_and_identity(self):
        baseline, base = decode(run())
        prof, policies = decode(run("--system-dns", "--external-password-manager"))
        self.assertEqual(prof["PayloadUUID"], baseline["PayloadUUID"])
        self.assertEqual(prof["PayloadIdentifier"], baseline["PayloadIdentifier"])
        self.assertEqual(policies["DnsOverHttpsMode"], "off")
        self.assertIs(policies["PasswordManagerEnabled"], False)
        self.assertEqual({k:v for k,v in policies.items() if k in base}, base)
        self.assertEqual(run().stdout, run().stdout)

    def test_published_profiles(self):
        self.assertEqual(run().stdout, (ROOT/"profiles/baseline.mobileconfig").read_bytes())
        self.assertEqual(run("--system-dns", "--external-password-manager").stdout,
                         (ROOT/"profiles/local-dns.mobileconfig").read_bytes())

    def test_no_overwrite_and_dry_run(self):
        with tempfile.TemporaryDirectory() as d:
            target = Path(d)/"out.mobileconfig"
            self.assertEqual(run("--dry-run", "--output", str(target)).returncode, 0)
            self.assertFalse(target.exists())
            self.assertEqual(run("--output", str(target)).returncode, 0)
            before = target.read_bytes()
            self.assertNotEqual(run("--output", str(target)).returncode, 0)
            self.assertEqual(target.read_bytes(), before)
            link = Path(d)/"link"
            link.symlink_to(Path(d)/"missing")
            self.assertNotEqual(run("--output", str(link)).returncode, 0)
            self.assertFalse((Path(d)/"missing").exists())

    def test_removed_unsafe_modes(self):
        for arg in ("--apply", "--restore", "--interactive", "--unknown", "--output"):
            self.assertNotEqual(run(arg).returncode, 0)

    def test_audit(self):
        expected = expected_policies(ROOT/"profiles/local-dns.mobileconfig")
        report = {"chromePolicies": {k: {"value":v, "level":"mandatory", "source":"platform"}
                                     for k,v in expected.items()}}
        self.assertEqual(audit(expected, report), [])
        report["chromePolicies"]["BraveP3AEnabled"]["value"] = 0
        report["chromePolicies"]["BraveStatsPingEnabled"]["ignored"] = True
        del report["chromePolicies"]["DnsOverHttpsMode"]
        self.assertEqual(len(audit(expected, report)), 3)
        with self.assertRaises(ValueError):
            audit(expected, {})


if __name__ == "__main__":
    unittest.main()
