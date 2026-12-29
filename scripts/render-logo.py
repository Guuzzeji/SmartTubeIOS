#!/usr/bin/env python3
"""Draws the UncTube logo (Unc, a play button with a moustache) and writes every PNG the
app and README use. Needs Google Chrome for SVG rendering.

    python3 scripts/render-logo.py
"""

import pathlib
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
ASSETS = ROOT / "SmartTubeApp/SmartTubeApp/Assets.xcassets"
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

TRIANGLE = "M372 262 L372 762 L792 512Z"
MOUSTACHE = (
    "M0 -38 C-45 -85 -125 -70 -165 -15 C-190 20 -225 25 -255 5 C-240 75 -165 105 -95 85 C-50 72 -15 45 0 20 "
    "C15 45 50 72 95 85 C165 105 240 75 255 5 C225 25 190 20 165 -15 C125 -70 45 -85 0 -38Z"
)
FACE_X = 492  # the eyes, eyebrows and moustache share this centre line
EYES = (FACE_X - 82, FACE_X + 82)

# Each gradient runs top to bottom. iOS adds the tint colour to the greyscale one.
LIGHT = dict(back=("#ff4133", "#ff1420", "#e0001b"), glow=0.08, play=("#ffffff", "#ffe9d2"),
             hair=("#4a2a20", "#1e0f0b"), brow="#2e1812", shade="#7a0012")
DARK = dict(back=("#33302f", "#1d1b1b", "#0d0c0c"), glow=0.07, play=("#ff5a4d", "#f00025"),
            hair=("#ffffff", "#ffe9d2"), brow="#fff3e6", shade="#000000")
TINTED = DARK | dict(back=("#303030", "#1c1c1c", "#0d0d0d"), play=("#a8a8a8", "#6e6e6e"),
                     hair=("#ffffff", "#ededed"), brow="#ffffff")


def gradient(name: str, colors: tuple[str, ...], attributes: str = 'x2="0" y2="1"') -> str:
    stops = "".join(f'<stop offset="{i / (len(colors) - 1)}" stop-color="{c}"/>' for i, c in enumerate(colors))
    return f'<linearGradient id="{name}" {attributes}>{stops}</linearGradient>'


def shadow(name: str, color: str, dy: int, blur: int) -> str:
    return (f'<filter id="{name}" x="-30%" y="-60%" width="160%" height="240%">'
            f'<feDropShadow dx="0" dy="{dy}" stdDeviation="{blur}" flood-color="{color}" flood-opacity=".5"/></filter>')


def eyes(awake: bool, ink: str) -> str:
    if not awake:
        lids = " ".join(f"M{x - 36} 444 Q{x} 482 {x + 36} 444" for x in EYES)
        return f'<path d="{lids}" fill="none" stroke="{ink}" stroke-width="22" stroke-linecap="round"/>'
    return "".join(f'<ellipse cx="{x}" cy="446" rx="33" ry="39" fill="{ink}"/>'
                   f'<circle cx="{x + 11}" cy="431" r="11" fill="#fff"/>' for x in EYES)


def unc(theme: dict, awake: bool = True, corner: int = 0, viewbox: str = "0 0 1024 1024") -> str:
    """The logo on a 1024 canvas. iOS rounds app icons itself; `corner` is for every other use."""
    x, drop = FACE_X, 0 if awake else 22
    brows = (f"M{x - 128} {372 + drop} Q{x - 88} {336 + drop} {x - 44} {362 + drop} "
             f"M{x + 44} {362 + drop} Q{x + 88} {336 + drop} {x + 128} {372 + drop}")
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="{viewbox}"><defs>
{gradient("back", theme["back"])}
{gradient("play", theme["play"], 'gradientUnits="userSpaceOnUse" x1="0" y1="200" x2="0" y2="830"')}
{gradient("hair", theme["hair"])}
<radialGradient id="glow" cx=".5" cy="0" r=".8"><stop stop-color="#fff" stop-opacity="{theme["glow"]}"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></radialGradient>
{shadow("far", theme["shade"], 26, 26)}{shadow("near", theme["shade"], 12, 11)}</defs>
<rect width="1024" height="1024" rx="{corner}" fill="url(#back)"/>
<rect width="1024" height="1024" rx="{corner}" fill="url(#glow)"/>
<path d="{TRIANGLE}" fill="url(#play)" stroke="url(#play)" stroke-width="130" stroke-linejoin="round" filter="url(#far)"/>
<g filter="url(#near)"><path transform="translate({x} 602) scale(1.15)" d="{MOUSTACHE}" fill="url(#hair)"/></g>
{eyes(awake, "#120908")}
<path d="{brows}" fill="none" stroke="{theme["brow"]}" stroke-width="28" stroke-linecap="round"/></svg>"""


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


CORNER = 230
# The launch screen and boot view share this frame: a 180 pt tile centred in a 240 pt image.
LAUNCH = "-171 -171 1366 1366"

if __name__ == "__main__":
    render(unc(LIGHT), ASSETS / "AppIcon.appiconset/icon-1024.png", 1024)
    render(unc(DARK), ASSETS / "AppIcon.appiconset/icon-dark-1024.png", 1024)
    render(unc(TINTED), ASSETS / "AppIcon.appiconset/icon-tinted-1024.png", 1024)
    render(unc(LIGHT, awake=False, corner=CORNER, viewbox=LAUNCH), ASSETS / "LaunchIcon.imageset/unc-asleep.png", 720)
    render(unc(LIGHT, corner=CORNER, viewbox=LAUNCH), ASSETS / "LaunchIconAwake.imageset/unc-awake.png", 720)
    render(unc(LIGHT, corner=CORNER), ROOT / "docs/screenshots/logo.png", 720)
