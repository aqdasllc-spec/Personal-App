"""Draws the Auraaq icon (a page with an arched door and light inside it) for every platform. Needs Pillow and a Chromium path.
Usage: python3 tool/brand_icon.py <chromium>   (run from the project folder)"""
import glob, json, os, subprocess, sys, tempfile
from PIL import Image

PAGE = "M31.500 15H57L77 35V77.500A7.500 7.500 0 0 1 69.500 85H30.500A7.500 7.500 0 0 1 23 77.500V23.500A8.500 8.500 0 0 1 31.500 15Z"
FOLD = "M57 15L77 35H64.500A7.500 7.500 0 0 1 57 27.500Z"
DOOR = "M36.500 85V60.500C36.500 51.500 42 46 50 40C58 46 63.500 51.500 63.500 60.500V85Z"
LIGHT = "M41.500 85V61.500C41.500 55 45 51 50 46.800C55 51 58.500 55 58.500 61.500V85Z"
# the page without the folded corner and the door, for one-colour icons
MONO = "M31.500 15H53.500V28.500A10 10 0 0 0 63.500 38.500H77V77.500A7.500 7.500 0 0 1 69.500 85H63.500V60.500C63.500 51.500 58 46 50 40C42 46 36.500 51.500 36.500 60.500V85H30.500A7.500 7.500 0 0 1 23 77.500V23.500A8.500 8.500 0 0 1 31.500 15Z"
DARK, DEEP, INSIDE = "#6B2560", "#2A0B25", "#3A1233"
# from, to, and the line between them in the drawing's 100 x 100
PAPER, GOLD, GLOW = ("#FFFBF2", "#FBE6C6", 23, 15, 77, 85), ("#FFC868", "#F59A23", 57, 35, 77, 15), ("#FFD98A", "#F7A02B", 50, 46.8, 50, 85)
SHAPES = [(PAPER, PAGE), (GOLD, FOLD), (INSIDE, DOOR), (GLOW, LIGHT)]
RES = "android/app/src/main/res"

def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, "w").write(text)

def vector(size, viewport, group, paths):
    def one(c, d):
        if isinstance(c, str):
            return f'\n        <path android:fillColor="{c}" android:pathData="{d}" />'
        return f'''
        <path android:pathData="{d}">
            <aapt:attr name="android:fillColor">
                <gradient android:type="linear" android:startX="{c[2]}" android:startY="{c[3]}" android:endX="{c[4]}" android:endY="{c[5]}" android:startColor="{c[0]}" android:endColor="{c[1]}" />
            </aapt:attr>
        </path>'''
    body = "".join(one(c, d) for c, d in paths)
    return f'''<?xml version="1.0" encoding="utf-8"?>
<!-- Made by tool/brand_icon.py -->
<vector xmlns:android="http://schemas.android.com/apk/res/android" xmlns:aapt="http://schemas.android.com/aapt" android:width="{size}dp" android:height="{size}dp"
    android:viewportWidth="{viewport}" android:viewportHeight="{viewport}">
    <group {group}>{body}
    </group>
</vector>
'''

# Android shows the middle 72 of 108; the page is 90% of the drawing's size there.
K = 0.72 * 0.9
fit = f'android:scaleX="{K:.4f}" android:scaleY="{K:.4f}" android:translateX="{54-50*K:.3f}" android:translateY="{54-50*K:.3f}"'
write(f"{RES}/drawable/ic_launcher_foreground.xml", vector(108, 108, fit, SHAPES))
write(f"{RES}/drawable/ic_launcher_monochrome.xml", vector(108, 108, fit, [("#FFFFFF", d) for d in (MONO, FOLD, LIGHT)]))
S = 22 / 70
write(f"{RES}/drawable/ic_stat_auraaq.xml", vector(24, 24, f'android:scaleX="{S:.4f}" android:scaleY="{S:.4f}" android:translateX="{12-50*S:.3f}" android:translateY="{12-50*S:.3f}"', [("#FFFFFF", d) for d in (MONO, FOLD, LIGHT)]))
write(f"{RES}/drawable/ic_launcher_background.xml", f'''<?xml version="1.0" encoding="utf-8"?>
<!-- Made by tool/brand_icon.py -->
<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="rectangle">
    <gradient android:angle="315" android:startColor="{DARK}" android:endColor="{DEEP}" />
</shape>
''')
write(f"{RES}/mipmap-anydpi-v26/ic_launcher.xml", '''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />
</adaptive-icon>
''')

def svg(radius, inset=0):
    k = (100 - 2 * inset) / 100
    defs = f'<linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop stop-color="{DARK}"/><stop offset="1" stop-color="{DEEP}"/></linearGradient>'
    art = ""
    for i, (c, d) in enumerate(SHAPES):
        if not isinstance(c, str):
            defs += f'<linearGradient id="s{i}" gradientUnits="userSpaceOnUse" x1="{c[2]}" y1="{c[3]}" x2="{c[4]}" y2="{c[5]}"><stop stop-color="{c[0]}"/><stop offset="1" stop-color="{c[1]}"/></linearGradient>'
        art += f'<path d="{d}" fill="{c if isinstance(c, str) else f"url(#s{i})"}"/>'
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 100 100"><defs>{defs}</defs>
<g transform="translate({inset} {inset}) scale({k})"><rect width="100" height="100" rx="{radius}" fill="url(#g)"/><g transform="translate(5 5) scale(.9)">{art}</g></g></svg>'''

def render(radius, inset=0):
    with tempfile.TemporaryDirectory() as t:
        open(f"{t}/i.html", "w").write(f"<style>*{{margin:0}}svg{{display:block}}</style>{svg(radius, inset)}")
        subprocess.run([sys.argv[1], "--headless", "--no-sandbox", "--window-size=1024,1024", "--hide-scrollbars", "--default-background-color=00000000", f"--screenshot={t}/i.png", f"file://{t}/i.html"], check=True, capture_output=True)
        return Image.open(f"{t}/i.png").convert("RGBA").copy()

def save(img, path, n, opaque=False):
    r = img.resize((n, n), Image.LANCZOS)
    (r.convert("RGB") if opaque else r).save(path, optimize=True)

rounded, square, mac = render(22), render(0), render(22, 9)
for d, n in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
    save(rounded, f"{RES}/mipmap-{d}/ic_launcher.png", n)
for p in glob.glob("ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png") :
    save(square, p, Image.open(p).size[0], opaque=True)  # iOS rounds the corners itself and refuses transparency
for p in glob.glob("macos/Runner/Assets.xcassets/AppIcon.appiconset/*.png"):
    save(mac, p, Image.open(p).size[0])
rounded.save("windows/runner/resources/app_icon.ico", sizes=[(n, n) for n in (16, 24, 32, 48, 64, 128, 256)])
save(rounded, "assets/brand/logo.png", 384)
