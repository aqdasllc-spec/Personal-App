"""Draws the Auraaq icon (a page with an arched door) for every platform. Needs Pillow and a Chromium path.
Usage: python3 tool/brand_icon.py <chromium>   (run from the project folder)"""
import glob, json, os, subprocess, sys, tempfile
from PIL import Image

PAGE = "M31 17H58L76 35V76A7 7 0 0 1 69 83H63V63C63 55 57 52 50 45C43 52 37 55 37 63V83H31A7 7 0 0 1 24 76V24A7 7 0 0 1 31 17Z"
FOLD = "M58 17L76 35H64A6 6 0 0 1 58 29Z"
# the page without the folded corner, for one-colour icons
MONO = "M31 17H54.500V29.500A9 9 0 0 0 63.500 38.500H76V76A7 7 0 0 1 69 83H63V63C63 55 57 52 50 45C43 52 37 55 37 63V83H31A7 7 0 0 1 24 76V24A7 7 0 0 1 31 17Z"
DARK, DEEP, CREAM, AMBER = "#4A1942", "#24091F", "#FFF4E3", "#FFB547"
RES = "android/app/src/main/res"

def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, "w").write(text)

def vector(size, viewport, group, paths):
    body = "".join(f'\n        <path android:fillColor="{c}" android:pathData="{d}" />' for c, d in paths)
    return f'''<?xml version="1.0" encoding="utf-8"?>
<!-- Made by tool/brand_icon.py -->
<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="{size}dp" android:height="{size}dp"
    android:viewportWidth="{viewport}" android:viewportHeight="{viewport}">
    <group {group}>{body}
    </group>
</vector>
'''

# Android shows the middle 72 of 108; the page is 92% of the drawing's size there.
K = 0.72 * 0.92
fit = f'android:scaleX="{K:.4f}" android:scaleY="{K:.4f}" android:translateX="{54-50*K:.3f}" android:translateY="{54-50*K:.3f}"'
write(f"{RES}/drawable/ic_launcher_foreground.xml", vector(108, 108, fit, [(CREAM, PAGE), (AMBER, FOLD)]))
write(f"{RES}/drawable/ic_launcher_monochrome.xml", vector(108, 108, fit, [("#FFFFFF", MONO), ("#FFFFFF", FOLD)]))
S = 22 / 66
write(f"{RES}/drawable/ic_stat_auraaq.xml", vector(24, 24, f'android:scaleX="{S:.4f}" android:scaleY="{S:.4f}" android:translateX="{12-50*S:.3f}" android:translateY="{12-50*S:.3f}"', [("#FFFFFF", MONO), ("#FFFFFF", FOLD)]))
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
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 100 100"><defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop stop-color="{DARK}"/><stop offset="1" stop-color="{DEEP}"/></linearGradient></defs>
<g transform="translate({inset} {inset}) scale({k})"><rect width="100" height="100" rx="{radius}" fill="url(#g)"/><g transform="translate(4 4) scale(.92)"><path d="{PAGE}" fill="{CREAM}"/><path d="{FOLD}" fill="{AMBER}"/></g></g></svg>'''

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
