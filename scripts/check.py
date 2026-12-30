#!/usr/bin/env python3
"""Checks that every pull request must pass before it is merged.

  python3 scripts/check.py                     # check the files as they are
  python3 scripts/check.py --base origin/main  # also: a changed KiwiFarm needs a new version

Runs the Python and KiwiFarm tests too. Needs git and Lua 5.1 (apt-get install lua5.1), the
version WoW uses. No API key or network needed.
"""
import argparse
import re
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ADDON = "addon/KiwiFarm"
TOC = f"{ADDON}/KiwiFarm.toc"
ZIP = "dist/KiwiFarm.zip"
TESTS = [
    [sys.executable, "-m", "unittest", "discover", "-s", "tests", "-p", "test_*.py"],
    ["lua5.1", "tests/kiwifarm/run.lua"],
    ["lua5.1", "tests/kiwifarm/standalone.lua"],
    ["lua5.1", "tests/kiwifarm/tooltip.lua"],
]
errors = []


def run(*cmd):
    return subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, errors="replace")


def git(*args):
    r = run("git", *args)
    if r.returncode:
        sys.exit(f"git {' '.join(args)}: {r.stderr.strip()}")
    return r.stdout


def text(name):
    return (ROOT / name).read_text(encoding="utf-8-sig", errors="replace")


def toc_version(toc):
    m = re.search(r"^## Version:\s*(\S+)", toc, re.M)
    return m.group(1) if m else None


def check_files(files):
    if ".env" in files:
        errors.append(".env is in the repo: it holds the API key")
    for f in files:
        if f.endswith(".lua"):
            r = run("luac5.1", "-p", f)
            if r.returncode:
                errors.append(f"{f}: {r.stderr.strip()}")
        if f.endswith(".py"):
            try:
                compile((ROOT / f).read_bytes(), f, "exec")
            except SyntaxError as e:
                errors.append(f"{f}: {e}")
        if f.endswith((".lua", ".toc", ".xml", ".md", ".py", ".yml")):
            if re.search(r"^(<{7} |>{7} )", text(f), re.M):
                errors.append(f"{f}: merge conflict marker")


def check_addon(files):
    toc = text(TOC)
    for line in toc.splitlines():
        line = line.strip()
        # Compare with git's list, so a wrong upper/lower case fails too.
        if line and not line.startswith("#") and f"{ADDON}/{line}".replace("\\", "/") not in files:
            errors.append(f"KiwiFarm.toc lists {line}, which is not in the repo")

    version = toc_version(toc)
    newest = re.search(r"^## (\S+)", text(f"{ADDON}/CHANGELOG.md"), re.M)
    if not version:
        errors.append("KiwiFarm.toc has no ## Version")
    elif not newest or newest.group(1) != version:
        errors.append(f"newest CHANGELOG.md entry is {newest and newest.group(1)}, KiwiFarm.toc says {version}")

    # Compare contents, not bytes: another zlib may compress the same files differently.
    want = {f"KiwiFarm/{f[len(ADDON) + 1:]}": (ROOT / f).read_bytes()
            for f in files if f.startswith(ADDON + "/")}
    with zipfile.ZipFile(ROOT / ZIP) as z:
        packed = {name: z.read(name) for name in z.namelist()}
    if packed != want:
        errors.append(f"{ZIP} doesn't match {ADDON}: run scripts/build_addon.py")


def check_bumped(base):
    base = git("merge-base", base, "HEAD").strip()
    changed = git("diff", "--name-only", base, "HEAD", "--", ADDON).splitlines()
    if any(not f.endswith(".md") for f in changed):
        if toc_version(git("show", f"{base}:{TOC}")) == toc_version(text(TOC)):
            errors.append("KiwiFarm changed but its version did not")


def check_tests():
    for cmd in TESTS:
        r = run(*cmd)
        if r.returncode:
            errors.append(f"{' '.join(cmd[1:])} failed:\n{(r.stdout + r.stderr).strip()[-3000:]}")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--base", help="branch or commit to compare the KiwiFarm version with")
    args = ap.parse_args()
    if not (shutil.which("lua5.1") and shutil.which("luac5.1")):
        sys.exit("lua5.1 not found: apt-get update && apt-get install -y lua5.1")

    files = {f for f in git("ls-files").splitlines() if (ROOT / f).is_file()}
    check_files(sorted(files))
    check_addon(files)
    if args.base:
        check_bumped(args.base)
    check_tests()

    for e in errors:
        print(f"FAIL  {e}")
    print(f"{len(files)} files, {len(TESTS)} test runs, {len(errors)} problems")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
