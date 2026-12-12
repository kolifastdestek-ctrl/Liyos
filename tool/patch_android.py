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
gradle.write_text(g2)

print("Manifest:\n", m)
print("Gradle minSdk satırları:", [l for l in g2.splitlines() if "minSdk" in l])
if "RECORD_AUDIO" not in m:
    sys.exit("İzinler eklenemedi")
