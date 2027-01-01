# SPDX-License-Identifier: GPL-3.0-or-later
"""No credential, private path or private address may enter the repository.

Run it before a push:  python tests/test_private.py
It reads the tracked files, and the whole tree where there is no Git.
"""
import re, subprocess, unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SKIP = {"build", "build-native", "node_modules", "local", "out", "home", "bin", ".godot", ".git", "generated", "city"}
# The patterns are split so that this file does not match itself.
SECRET = re.compile("|".join([
    "gh[pousr]" r"_[A-Za-z0-9]{30,}", "github" r"_pat_[A-Za-z0-9_]{30,}", r"\bsk" r"-[A-Za-z0-9_-]{24,}", "AK" r"IA[0-9A-Z]{16}",
    "AI" r"za[0-9A-Za-z_-]{35}", "xox" r"[abprs]-[0-9A-Za-z-]{10,}", r"\bhf" r"_[A-Za-z0-9]{30,}", "gl" r"pat-[A-Za-z0-9_-]{18,}",
    "BEGIN " r"(?:[A-Z]+ )?PRIVATE KEY", "eyJ" r"hbGciOi[A-Za-z0-9_-]{20,}"]))
PRIVATE = re.compile("|".join([
    r"/Users/(?!Shared\b|runner\b)[A-Za-z][\w.-]+/", r"(?i:c:[\\/]+users[\\/]+(?!public\b|runner)[a-z][\w.-]+[\\/])",
    r"\b192\.168\.\d{1,3}\.\d{1,3}\b", "private" r"relay\.appleid"]))
NAMES = re.compile(r"(^|/)(\.env(\..+)?|id_(rsa|ed25519|ecdsa)|credentials\.json|export_credentials\.cfg|remote\.json|[^/]+\.(pem|p12|pfx|jks|keystore))$|^local/")


def tracked():
    git = subprocess.run(["git", "ls-files", "-z"], cwd=ROOT, capture_output=True)
    if git.returncode == 0 and git.stdout:
        return [n for n in git.stdout.decode().split("\0") if n]
    return [p.relative_to(ROOT).as_posix() for p in ROOT.rglob("*")
            if not SKIP & set(p.relative_to(ROOT).parts[:-1]) and p.is_file() and p.suffix != ".log"]


class Private(unittest.TestCase):
    def test_nothing_private(self):
        found = []
        for name in tracked():
            path = ROOT/name
            if NAMES.search(name):
                found.append(f"{name}: a file of this kind stays private")
            if not path.is_file() or path.stat().st_size > 8_000_000:
                continue
            data = path.read_bytes()
            if b"\0" in data[:4096]:
                continue
            for number, line in enumerate(data.decode("utf8", "replace").splitlines(), 1):
                # The value itself is not printed: logs travel.
                if SECRET.search(line):
                    found.append(f"{name}:{number}: looks like a credential")
                elif PRIVATE.search(line):
                    found.append(f"{name}:{number}: private path or address")
        self.assertEqual(found, [], "\n".join(found[:40]))

    def test_the_patterns_work(self):
        for text in ("ghp" + "_" + "a1"*18, "-----BEGIN OPENSSH " + "PRIVATE KEY-----", "sk" + "-ant-" + "x1"*20):
            self.assertRegex(text, SECRET)
        for text in ("/Users" + "/someone/x", "C:\\Users" + "\\someone\\x", "192.168" + ".1.20"):
            self.assertRegex(text, PRIVATE)
        for name in ("local/remote.json", "a/.env", "key.pem"):
            self.assertRegex(name, NAMES)


if __name__ == "__main__":
    unittest.main()
