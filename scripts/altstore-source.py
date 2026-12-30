#!/usr/bin/env python3
"""Write the AltStore source JSON for one IPA to stdout.

    scripts/altstore-source.py build/UncTube.ipa <owner/repo> <tag> > build/altstore.json

Versions, minimum iOS and privacy strings come from the IPA itself, because AltStore refuses
an app whose source does not match its Info.plist. Format:
https://faq.altstore.io/developers/make-a-source
"""

import json
import plistlib
import re
import sys
import zipfile
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ENTITLEMENTS = [
    "SmartTubeApp/SmartTubeApp/SmartTubeApp.entitlements",
    "SmartTubeApp/ShareExtension/SmartTubeShareExtension.entitlements",
]
SCREENSHOTS = ["featured", "popular", "watch", "search", "account"]


def main(ipa: str, repo: str, tag: str) -> None:
    with zipfile.ZipFile(ipa) as archive:
        plists = [
            plistlib.loads(archive.read(name))
            for name in sorted(archive.namelist(), key=len)
            if re.fullmatch(r"Payload/[^/]+\.app/(PlugIns/[^/]+\.appex/)?Info\.plist", name)
        ]
    app = plists[0]
    channel = " Nightly" if tag == "nightly" else ""
    raw = f"https://raw.githubusercontent.com/{repo}/{tag}"
    source = {
        "name": f"UncTube{channel}",
        "subtitle": "A YouTube client for iPhone without Shorts.",
        "website": "https://guuzzeji.github.io/UncTube/",
        "tintColor": "#FF0000",
        "apps": [
            {
                "name": app["CFBundleDisplayName"] + channel,
                "bundleIdentifier": app["CFBundleIdentifier"],
                "developerName": repo.split("/")[0],
                "subtitle": "YouTube without Shorts.",
                "localizedDescription": "A native YouTube client for iPhone, modelled on the classic 2011 "
                "iPhone YouTube app. Five tabs, plain video lists, no Shorts, no ads.",
                "iconURL": f"{raw}/SmartTubeApp/SmartTubeApp/Assets.xcassets/AppIcon.appiconset/icon-1024.png",
                "tintColor": "#FF0000",
                "category": "entertainment",
                "screenshots": [f"{raw}/docs/screenshots/{name}.png" for name in SCREENSHOTS],
                "versions": [
                    {
                        "version": app["CFBundleShortVersionString"],
                        "buildVersion": app["CFBundleVersion"],
                        "date": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                        "localizedDescription": f"https://github.com/{repo}/releases/tag/{tag}",
                        "downloadURL": f"https://github.com/{repo}/releases/download/{tag}/{Path(ipa).name}",
                        "size": Path(ipa).stat().st_size,
                        "minOSVersion": app["MinimumOSVersion"],
                    }
                ],
                "appPermissions": {
                    "entitlements": sorted({k for f in ENTITLEMENTS for k in plistlib.loads((ROOT / f).read_bytes())}),
                    "privacy": {k: v for p in plists for k, v in p.items() if k.endswith("UsageDescription")},
                },
            }
        ],
        "news": [],
    }
    json.dump(source, sys.stdout, indent=2, ensure_ascii=False)
    print()


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])
