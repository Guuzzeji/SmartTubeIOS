#!/usr/bin/env python3
"""Draws the UncTube logo (an LCD take on the 2009 iPhone YouTube icon) and writes every
PNG the app and README use. Needs Google Chrome for SVG rendering.

    python3 scripts/render-logo.py
"""

import pathlib
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
ASSETS = ROOT / "SmartTubeApp/SmartTubeApp/Assets.xcassets"
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

DEFS = """
<linearGradient id="cream" x2="0" y2="1"><stop stop-color="#f1e3c4"/><stop offset=".55" stop-color="#d2b283"/><stop offset="1" stop-color="#a87f4e"/></linearGradient>
<linearGradient id="night" x2="0" y2="1"><stop stop-color="#4a3a29"/><stop offset="1" stop-color="#1b130c"/></linearGradient>
<linearGradient id="silver" x2="0" y2="1"><stop stop-color="#fbfbfb"/><stop offset=".5" stop-color="#b9bcc0"/><stop offset="1" stop-color="#7d8186"/></linearGradient>
<linearGradient id="bezel" x2="0" y2="1"><stop stop-color="#3b3d40"/><stop offset=".12" stop-color="#17181a"/><stop offset="1" stop-color="#060607"/></linearGradient>
<radialGradient id="lit" cx=".5" cy=".42" r=".75"><stop stop-color="#d3e6e4"/><stop offset=".45" stop-color="#7fa5a8"/><stop offset="1" stop-color="#2c4a55"/></radialGradient>
<linearGradient id="dead" x2="0" y2="1"><stop stop-color="#26292c"/><stop offset="1" stop-color="#0f1113"/></linearGradient>
<linearGradient id="gloss" x2="0" y2="1"><stop stop-color="#fff" stop-opacity=".62"/><stop offset="1" stop-color="#fff" stop-opacity=".1"/></linearGradient>
<clipPath id="panel"><rect x="156" y="262" width="712" height="412" rx="16"/></clipPath>
<filter id="soft" x="-30%" y="-200%" width="160%" height="500%"><feGaussianBlur stdDeviation="16"/></filter>
"""


def tv(on: bool) -> str:
    """The TV on a 1024 canvas. `on` lights the panel; the frame is identical either way."""
    screen, gloss = ("lit", 1) if on else ("dead", 0.22)
    play = '<path d="M440 372 L440 564 Q440 584 458 574 L616 482 Q632 468 616 456 L458 362 Q440 352 440 372Z" fill="#fff" fill-opacity=".94"/>'
    led = "#7dff9b" if on else "#e5352b"
    return f"""
<ellipse cx="512" cy="836" rx="262" ry="18" fill="#000" fill-opacity=".45" filter="url(#soft)"/>
<path d="M452 716 H572 L588 806 H436Z" fill="url(#silver)"/>
<rect x="292" y="796" width="440" height="36" rx="18" fill="url(#silver)"/>
<rect x="116" y="222" width="792" height="510" rx="46" fill="url(#silver)"/>
<rect x="126" y="232" width="772" height="490" rx="38" fill="url(#bezel)"/>
<g clip-path="url(#panel)">
  <rect x="156" y="262" width="712" height="412" fill="url(#{screen})"/>
  {play if on else ""}
  <path d="M156 262 H868 V396 Q520 418 156 512Z" fill="url(#gloss)" opacity="{gloss}"/>
</g>
<circle cx="512" cy="698" r="8" fill="{led}"/>"""


def svg(body: str, viewbox: str = "0 0 1024 1024") -> str:
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{viewbox}"><defs>{DEFS}</defs>{body}</svg>'


def render(markup: str, out: pathlib.Path, size: int) -> None:
    out.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        page = pathlib.Path(tmp) / "logo.html"
        page.write_text(f"<style>*{{margin:0}}svg{{display:block;width:{size}px;height:{size}px}}</style>{markup}")
        subprocess.run(
            [CHROME, "--headless", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=1",
             "--default-background-color=00000000", f"--user-data-dir={tmp}/profile",
             f"--window-size={size},{size}", f"--screenshot={out}", page.as_uri()],
            check=True, capture_output=True, timeout=60,
        )
    print(out.relative_to(ROOT))


def icon(background: str) -> str:
    return svg(f'<rect width="1024" height="1024" fill="url(#{background})"/>' + tv(on=True))


# Transparent art is cropped to the TV so the launch screen and boot view share one frame.
CROP = "92 92 840 840"

if __name__ == "__main__":
    render(icon("cream"), ASSETS / "AppIcon.appiconset/icon-1024.png", 1024)
    render(icon("night"), ASSETS / "AppIcon.appiconset/icon-dark-1024.png", 1024)
    render(svg(tv(on=False), CROP), ASSETS / "LaunchIcon.imageset/tv-off.png", 720)
    render(svg(tv(on=True), CROP), ASSETS / "LaunchIconLit.imageset/tv-on.png", 720)
    render(svg(tv(on=True), CROP), ROOT / "docs/screenshots/logo.png", 720)
