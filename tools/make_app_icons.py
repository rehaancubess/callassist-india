#!/usr/bin/env python3
"""Cuts every iOS and Android app icon size from the rendered Cove sources.

    RENDER_APP_ICON=1 flutter test test/tools/app_icon_render_test.dart
    python3 tools/make_app_icons.py

iOS gets opaque squares (the App Store rejects icons with transparency; iOS
rounds the corners itself). Android gets legacy squares for old launchers and
an adaptive icon: a night-green background plus Cove as a transparent
foreground, so circle and squircle launchers crop the background, not Cove.
"""

from __future__ import annotations

import json
import pathlib

from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCE = ROOT / "assets" / "branding" / "app_icon_source.png"
FOREGROUND = ROOT / "assets" / "branding" / "app_icon_foreground.png"
IOS = ROOT / "ios" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
RES = ROOT / "android" / "app" / "src" / "main" / "res"

# Must match iconBackground in test/tools/app_icon_render_test.dart.
BACKGROUND = "#1E2A1F"

# Launcher icon is 48dp; the adaptive foreground layer is 108dp.
DENSITIES = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}


def resized(image: Image.Image, px: int) -> Image.Image:
    return image.resize((px, px), Image.LANCZOS)


def main() -> None:
    full = Image.open(SOURCE).convert("RGB")
    foreground = Image.open(FOREGROUND).convert("RGBA")

    contents = json.loads((IOS / "Contents.json").read_text())
    for entry in contents["images"]:
        points = float(entry["size"].split("x")[0])
        scale = int(entry["scale"].rstrip("x"))
        resized(full, round(points * scale)).save(IOS / entry["filename"])

    for name, factor in DENSITIES.items():
        folder = RES / ("mipmap-" + name)
        folder.mkdir(exist_ok=True)
        resized(full, round(48 * factor)).save(folder / "ic_launcher.png")
        resized(foreground, round(108 * factor)).save(folder / "ic_launcher_foreground.png")

    anydpi = RES / "mipmap-anydpi-v26"
    anydpi.mkdir(exist_ok=True)
    (anydpi / "ic_launcher.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@color/ic_launcher_background" />\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground" />\n'
        "</adaptive-icon>\n"
    )
    (RES / "values" / "ic_launcher_background.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<resources>\n"
        '    <color name="ic_launcher_background">{}</color>\n'
        "</resources>\n".format(BACKGROUND)
    )
    print("wrote", len(contents["images"]), "iOS icons and",
          len(DENSITIES), "Android densities + adaptive icon")
    make_splash()


# The launch screen matches the phone's light or dark mode, so it hands over to
# the first app screen without a flash. These are the app's own canvas colours
# (AppPalette.light/dark.canvas in lib/theme/app_theme.dart).
SPLASH_BACKGROUND = {"light": "#F5F4EC", "dark": "#0D1611"}
SPLASH_POINTS = 200  # iOS launch image, in points
SPLASH_DP = 180  # Android before 12: Cove centred over the colour
ANDROID12_CANVAS_DP = 288  # Android 12+ splash icon; the system masks it to 192dp
ANDROID12_COVE_DP = 150


def make_splash() -> None:
    cove = {
        mode: Image.open(ROOT / "assets" / "branding" / f"splash_cove_{mode}.png").convert("RGBA")
        for mode in ("light", "dark")
    }

    images = IOS.parent / "LaunchImage.imageset"
    entries = []
    for mode, suffix in (("light", ""), ("dark", "Dark")):
        for scale in (1, 2, 3):
            name = "LaunchImage{}{}.png".format(suffix, "" if scale == 1 else f"@{scale}x")
            resized(cove[mode], SPLASH_POINTS * scale).save(images / name)
            entry = {"idiom": "universal", "filename": name, "scale": f"{scale}x"}
            if mode == "dark":
                entry["appearances"] = [{"appearance": "luminosity", "value": "dark"}]
            entries.append(entry)
    (images / "Contents.json").write_text(
        json.dumps({"images": entries, "info": {"version": 1, "author": "xcode"}}, indent=2) + "\n"
    )

    def srgb(hex_colour: str) -> dict:
        r, g, b = (int(hex_colour[i:i + 2], 16) for i in (1, 3, 5))
        return {"color-space": "srgb", "components": {
            "red": f"0x{r:02X}", "green": f"0x{g:02X}", "blue": f"0x{b:02X}", "alpha": "1.000"}}

    colourset = IOS.parent / "LaunchBackground.colorset"
    colourset.mkdir(exist_ok=True)
    (colourset / "Contents.json").write_text(json.dumps({
        "colors": [
            {"idiom": "universal", "color": srgb(SPLASH_BACKGROUND["light"])},
            {"idiom": "universal", "color": srgb(SPLASH_BACKGROUND["dark"]),
             "appearances": [{"appearance": "luminosity", "value": "dark"}]},
        ],
        "info": {"version": 1, "author": "xcode"},
    }, indent=2) + "\n")

    for mode, night in (("light", ""), ("dark", "-night")):
        for name, factor in DENSITIES.items():
            folder = RES / f"drawable{night}-{name}"
            folder.mkdir(exist_ok=True)
            resized(cove[mode], round(SPLASH_DP * factor)).save(folder / "splash_cove.png")
            canvas = Image.new("RGBA", (round(ANDROID12_CANVAS_DP * factor),) * 2, (0, 0, 0, 0))
            small = resized(cove[mode], round(ANDROID12_COVE_DP * factor))
            offset = (canvas.width - small.width) // 2
            canvas.paste(small, (offset, offset), small)
            canvas.save(folder / "splash_icon.png")
        values = RES / f"values{night}"
        values.mkdir(exist_ok=True)
        (values / "colors.xml").write_text(
            '<?xml version="1.0" encoding="utf-8"?>\n'
            "<resources>\n"
            '    <color name="splash_background">{}</color>\n'
            "</resources>\n".format(SPLASH_BACKGROUND[mode])
        )
    print("wrote iOS launch image + colour and Android splash for light and dark")


if __name__ == "__main__":
    main()
