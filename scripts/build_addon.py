"""Pack addon/KiwiFarm into dist/KiwiFarm.zip, ready to unzip into Interface/AddOns.

    python3 scripts/build_addon.py            # pack as is
    python3 scripts/build_addon.py --prices   # refresh Prices.lua from the AH API first

The zip holds one folder, KiwiFarm/, with everything in addon/KiwiFarm (including the Libs
and Localization folders), so unzipping it into Interface/AddOns is a complete install, fresh
or over an old one. The zip is byte-for-byte reproducible, so it only changes in git when the
addon does.
"""
import argparse
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "addon" / "KiwiFarm"
OUT = ROOT / "dist" / "KiwiFarm.zip"

def addon_files():
    """Every file under addon/KiwiFarm, as sorted forward-slash paths (stable zip order)."""
    return sorted(p.relative_to(SRC).as_posix() for p in SRC.rglob("*") if p.is_file())


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--prices", action="store_true", help="run scripts/kiwifarm_prices.py first")
    args = ap.parse_args()
    if args.prices:
        subprocess.run([sys.executable, str(ROOT / "scripts" / "kiwifarm_prices.py")], check=True)

    OUT.parent.mkdir(exist_ok=True)
    with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED) as z:
        for name in addon_files():
            info = zipfile.ZipInfo(f"KiwiFarm/{name}", date_time=(2026, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o644 << 16
            z.writestr(info, (SRC / name).read_bytes())
    version = next((l.split(":", 1)[1].strip() for l in (SRC / "KiwiFarm.toc").read_text().splitlines()
                    if l.startswith("## Version:")), "?")
    print(f"wrote {OUT.relative_to(ROOT)} (KiwiFarm {version}, {OUT.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    main()
