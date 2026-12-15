"""flutter create ile üretilen Android iskeletine Liyos ayarlarını uygular."""
import pathlib
import re
import sys

root = pathlib.Path(__file__).resolve().parent.parent
android = root / "android"

# 1) İzinler ve uygulama adı
manifest = android / "app" / "src" / "main" / "AndroidManifest.xml"
m = manifest.read_text()
perms = [
    "android.permission.INTERNET",
    "android.permission.POST_NOTIFICATIONS",
    "android.permission.ACCESS_NETWORK_STATE",
    "android.permission.CAMERA",
    "android.permission.RECORD_AUDIO",
    "android.permission.MODIFY_AUDIO_SETTINGS",
    "android.permission.WAKE_LOCK",
    "android.permission.BLUETOOTH_CONNECT",
]
lines = "".join(
    f'    <uses-permission android:name="{p}"/>\n' for p in perms if p not in m
)
lines += '    <uses-feature android:name="android.hardware.camera" android:required="false"/>\n'
m = re.sub(r"(<manifest[^>]*>\n?)", lambda mo: mo.group(1) + lines, m, count=1)
m = re.sub(r'android:label="[^"]*"', 'android:label="Liyos"', m, count=1)
manifest.write_text(m)

# 2) minSdk
gradle = android / "app" / "build.gradle.kts"
if not gradle.exists():
    gradle = android / "app" / "build.gradle"
g = gradle.read_text()
g2 = g.replace("flutter.minSdkVersion", "24")
g2 = re.sub(r"minSdkVersion\s+\d+", "minSdkVersion 24", g2)
g2 = re.sub(r"compileSdk\s*=\s*[^\n]+", "compileSdk = 37", g2)
g2 = re.sub(r"compileSdkVersion\s+[^\n]+", "compileSdkVersion 37", g2)
# Lint (kod kontrol) SDK 37'yi tanımadığı için çöküyor: release'te kapat
if "checkReleaseBuilds" not in g2:
    if gradle.suffix == ".kts":
        lint = "\n    lint {\n        checkReleaseBuilds = false\n        abortOnError = false\n    }\n"
    else:
        lint = "\n    lint {\n        checkReleaseBuilds false\n        abortOnError false\n    }\n"
    g2 = re.sub(r"^(android\s*\{[ \t]*\n)", lambda mo: mo.group(1) + lint, g2, count=1, flags=re.M)
    if "checkReleaseBuilds" not in g2:
        sys.exit("lint bloğu eklenemedi")
gradle.write_text(g2)

# Gradle eklentisi bu SDK'yı "test edilmemiş" diye reddetmesin
props = android / "gradle.properties"
pt = props.read_text() if props.exists() else ""
if "suppressUnsupportedCompileSdk" not in pt:
    pt += "\nandroid.suppressUnsupportedCompileSdk=37\n"
props.write_text(pt)

print("Manifest:\n", m)
print("Gradle SDK satırları:", [l for l in g2.splitlines() if "Sdk" in l])
if "RECORD_AUDIO" not in m:
    sys.exit("İzinler eklenemedi")

# 3) Liyos logosu (eski tip + uyarlanabilir ikon)
import shutil
res = android / "app" / "src" / "main" / "res"
icons = root / "tool" / "icons" / "res"
for d in icons.iterdir():
    target = res / d.name
    target.mkdir(parents=True, exist_ok=True)
    for f in d.iterdir():
        shutil.copy(f, target / f.name)
anydpi = res / "mipmap-anydpi-v26"
anydpi.mkdir(parents=True, exist_ok=True)
xml = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@mipmap/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
"""
(anydpi / "ic_launcher.xml").write_text(xml)
(anydpi / "ic_launcher_round.xml").write_text(xml)
m = manifest.read_text()
if "android:roundIcon" not in m:
    m = m.replace('android:icon="@mipmap/ic_launcher"',
                  'android:icon="@mipmap/ic_launcher"\n        android:roundIcon="@mipmap/ic_launcher_round"', 1)
    manifest.write_text(m)
print("İkonlar kopyalandı:", sorted(p.name for p in res.iterdir()))

# Firebase Android, Dart başlamadan önce gelen bildirimleri de işleyebilsin.
shutil.copy(root / "tool" / "firebase_strings.xml", res / "values" / "liyos_firebase.xml")
