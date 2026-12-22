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
    "android.permission.REQUEST_INSTALL_PACKAGES",
    "android.permission.UPDATE_PACKAGES_WITHOUT_USER_ACTION",
    "android.permission.USE_BIOMETRIC",
    "android.permission.BLUETOOTH",
    "android.permission.ACCESS_FINE_LOCATION",
    "android.permission.ACCESS_COARSE_LOCATION",
    "android.permission.FOREGROUND_SERVICE",
    "android.permission.FOREGROUND_SERVICE_MICROPHONE",
    "android.permission.FOREGROUND_SERVICE_CAMERA",
]
lines = "".join(
    f'    <uses-permission android:name="{p}"/>\n' for p in perms if p not in m
)
lines += '    <uses-feature android:name="android.hardware.camera" android:required="false"/>\n'
m = re.sub(r"(<manifest[^>]*>\n?)", lambda mo: mo.group(1) + lines, m, count=1)
m = re.sub(r'android:label="[^"]*"', 'android:label="Liyos"', m, count=1)
share_filters = '''
            <intent-filter>
                <action android:name="android.intent.action.SEND"/>
                <category android:name="android.intent.category.DEFAULT"/>
                <data android:mimeType="image/*"/>
            </intent-filter>
            <intent-filter>
                <action android:name="android.intent.action.SEND_MULTIPLE"/>
                <category android:name="android.intent.category.DEFAULT"/>
                <data android:mimeType="image/*"/>
            </intent-filter>
            <intent-filter>
                <action android:name="android.intent.action.SEND"/>
                <category android:name="android.intent.category.DEFAULT"/>
                <data android:mimeType="text/plain"/>
            </intent-filter>
        '''
if "android.intent.action.SEND\"" not in m:
    if "</activity>" in m:
        m = m.replace("</activity>", share_filters + "</activity>", 1)
    else:
        m = re.sub(r"(<activity[^>]*?)\s*/>", lambda mo: mo.group(1) + ">" + share_filters + "</activity>", m, count=1)
if "CallForegroundService" not in m:
    m = m.replace("</application>",
        '    <service android:name=".CallForegroundService" android:exported="false" '
        'android:foregroundServiceType="microphone|camera"/>\n    </application>', 1)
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

# Bazı eklentiler (kütüphane modülleri) eski compileSdk ile derleniyor, bağımlılıkları 36+ istiyor:
# tüm alt projelerin compileSdk'sını 37'ye çek.
for rootg in (android / "build.gradle.kts", android / "build.gradle"):
    if rootg.exists():
        rt = rootg.read_text()
        if "LIYOS_SDK" not in rt:
            if rootg.suffix == ".kts":
                hook = """// LIYOS_SDK
subprojects {
    afterEvaluate {
        val ext = extensions.findByName("android")
        if (ext != null) {
            try {
                ext.withGroovyBuilder { setProperty("compileSdk", 37) }
            } catch (e: Exception) {
                try {
                    ext.withGroovyBuilder { "compileSdkVersion"(37) }
                } catch (e2: Exception) {
                }
            }
        }
    }
}
"""
            else:
                hook = """// LIYOS_SDK
subprojects {
    afterEvaluate { p ->
        if (p.hasProperty('android')) {
            p.android.compileSdkVersion 37
        }
    }
}
"""
            rootg.write_text(hook + rt)
            print("Kök gradle güncellendi:", rootg)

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

# 4) Bildirimler (Firebase Cloud Messaging)
m = manifest.read_text()
if "POST_NOTIFICATIONS" not in m:
    m = re.sub(r"(<manifest[^>]*>\n?)",
               lambda mo: mo.group(1) + '    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>\n', m, count=1)
if "default_notification_channel_id" not in m:
    meta = (
        '        <meta-data android:name="com.google.firebase.messaging.default_notification_channel_id" android:value="mesajlar"/>\n'
        '        <meta-data android:name="com.google.firebase.messaging.default_notification_icon" android:resource="@drawable/ic_stat_liyos"/>\n'
        '        <meta-data android:name="com.google.firebase.messaging.default_notification_color" android:resource="@color/liyos_green"/>\n'
    )
    m = re.sub(r"(<application[^>]*>\n?)", lambda mo: mo.group(1) + meta, m, count=1)
manifest.write_text(m)

drawable = res / "drawable"
drawable.mkdir(parents=True, exist_ok=True)
(drawable / "ic_stat_liyos.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp" android:height="24dp" android:viewportWidth="24" android:viewportHeight="24">
    <path android:fillColor="#FFFFFFFF"
        android:pathData="M12,21.35l-1.45,-1.32C5.4,15.36 2,12.28 2,8.5 2,5.42 4.42,3 7.5,3c1.74,0 3.41,0.81 4.5,2.09C13.09,3.81 14.76,3 16.5,3 19.58,3 22,5.42 22,8.5c0,3.78 -3.4,6.86 -8.55,11.54L12,21.35z"/>
</vector>
""")
values = res / "values"
values.mkdir(parents=True, exist_ok=True)
(values / "liyos_colors.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="liyos_green">#FF1DAA61</color>
</resources>
""")
# google-services eklentisi yerine, Firebase'in yerel (Android) tarafının okuduğu değerler
(values / "firebase_values.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string name="google_app_id" translatable="false">1:46170234696:android:470a8293ebdfca4a99dd7d</string>
    <string name="gcm_defaultSenderId" translatable="false">46170234696</string>
    <string name="google_api_key" translatable="false">AIzaSyADct3wMAWAAoDvPtjVHGyIEAvw2BXobH8</string>
    <string name="google_crash_reporting_api_key" translatable="false">AIzaSyADct3wMAWAAoDvPtjVHGyIEAvw2BXobH8</string>
    <string name="project_id" translatable="false">liyos-a91bb</string>
    <string name="google_storage_bucket" translatable="false">liyos-a91bb.firebasestorage.app</string>
</resources>
""")

# Bildirim kanalları: mesajlar (normal) ve aramalar (zil sesi + titreşim)
kt_dir = android / "app" / "src" / "main" / "kotlin" / "com" / "aileuygulama" / "liyos"
kt_dir.mkdir(parents=True, exist_ok=True)
for old in (android / "app" / "src" / "main").rglob("MainActivity.*"):
    old.unlink()
(kt_dir / "MainActivity.kt").write_text("""package com.aileuygulama.liyos

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import android.net.Uri
import android.view.WindowManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterFragmentActivity() {
    private var shareChannel: MethodChannel? = null
    private var updateChannel: MethodChannel? = null
    private var pendingShare: HashMap<String, Any>? = null
    private val ACTION = "com.aileuygulama.liyos.INSTALL_RESULT"

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, -1)
            if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
                @Suppress("DEPRECATION")
                val confirm = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                if (confirm != null) {
                    confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    context.startActivity(confirm)
                }
            } else if (status != PackageInstaller.STATUS_SUCCESS) {
                // Sessiz kurulum olmadı (bazı telefonlar engelliyor): Flutter tarafı normal yükleyiciyi açar.
                val msg = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE) ?: "kod $status"
                try {
                    updateChannel?.invokeMethod("failed", msg)
                } catch (e: Exception) {
                }
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val sc = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "liyos/share")
        shareChannel = sc
        sc.setMethodCallHandler { call, result ->
            if (call.method == "getShared") {
                val p = pendingShare
                pendingShare = null
                result.success(p)
            } else {
                result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "liyos/loc")
            .setMethodCallHandler { call, result ->
                if (call.method == "get") getLocation(result) else result.notImplemented()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "liyos/callsvc")
            .setMethodCallHandler { call, result ->
                try {
                    val svc = Intent(this, CallForegroundService::class.java)
                    if (call.method == "start") {
                        svc.putExtra("video", call.argument<Boolean>("video") ?: false)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(svc) else startService(svc)
                        runOnUiThread { window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) }
                        result.success(true)
                    } else if (call.method == "stop") {
                        stopService(svc)
                        runOnUiThread { window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) }
                        result.success(true)
                    } else {
                        result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.success(false)
                }
            }
        val uc = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "liyos/update")
        updateChannel = uc
        uc.setMethodCallHandler { call, result ->
                when (call.method) {
                    "versionCode" -> {
                        try {
                            val info = packageManager.getPackageInfo(packageName, 0)
                            @Suppress("DEPRECATION")
                            result.success(info.versionCode.toLong())
                        } catch (e: Exception) {
                            result.success(0L)
                        }
                    }
                    "install" -> {
                        try {
                            install(call.argument<String>("path")!!)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun getLocation(result: MethodChannel.Result) {
        try {
            val lm = getSystemService(Context.LOCATION_SERVICE) as LocationManager
            var best: Location? = null
            for (p in lm.getProviders(true)) {
                val l: Location? = try { lm.getLastKnownLocation(p) } catch (e: SecurityException) { null }
                if (l != null && (best == null || l.time > best.time)) best = l
            }
            val b = best
            if (b != null && System.currentTimeMillis() - b.time < 120000L) {
                result.success(hashMapOf("lat" to b.latitude, "lng" to b.longitude))
                return
            }
            val provs = lm.getProviders(true).filter { it != LocationManager.PASSIVE_PROVIDER }
            if (provs.isEmpty()) {
                if (b != null) result.success(hashMapOf("lat" to b.latitude, "lng" to b.longitude))
                else result.success(null)
                return
            }
            val finished = booleanArrayOf(false)
            val ls = ArrayList<LocationListener>()
            val finish: (Location?) -> Unit = { loc ->
                if (!finished[0]) {
                    finished[0] = true
                    for (x in ls) {
                        try { lm.removeUpdates(x) } catch (e: Exception) { }
                    }
                    val r = loc ?: b
                    if (r != null) result.success(hashMapOf("lat" to r.latitude, "lng" to r.longitude))
                    else result.success(null)
                }
            }
            for (p in provs) {
                val l = object : LocationListener {
                    override fun onLocationChanged(location: Location) { finish(location) }
                    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) { }
                    override fun onProviderEnabled(provider: String) { }
                    override fun onProviderDisabled(provider: String) { }
                }
                ls.add(l)
                @Suppress("DEPRECATION")
                lm.requestSingleUpdate(p, l, Looper.getMainLooper())
            }
            Handler(Looper.getMainLooper()).postDelayed({ finish(null) }, 15000L)
        } catch (e: Exception) {
            result.success(null)
        }
    }

    @Suppress("DEPRECATION")
    private fun streamUris(intent: Intent): List<Uri> {
        val out = ArrayList<Uri>()
        if (intent.action == Intent.ACTION_SEND) {
            val u = intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
            if (u != null) out.add(u)
        } else {
            val l = intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
            if (l != null) out.addAll(l)
        }
        return out
    }

    private fun handleShare(intent: Intent?): Boolean {
        if (intent == null) return false
        val action = intent.action
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return false
        val files = ArrayList<String>()
        var i = 0
        for (uri in streamUris(intent)) {
            try {
                val f = File(cacheDir, "share_" + System.currentTimeMillis() + "_" + i + ".bin")
                contentResolver.openInputStream(uri)?.use { input ->
                    f.outputStream().use { out -> input.copyTo(out) }
                }
                files.add(f.absolutePath)
                i++
            } catch (e: Exception) {
            }
        }
        val text = intent.getStringExtra(Intent.EXTRA_TEXT) ?: ""
        if (files.isEmpty() && text.isEmpty()) return false
        val map = HashMap<String, Any>()
        map["files"] = files
        map["text"] = text
        pendingShare = map
        intent.action = null
        return true
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (handleShare(intent)) {
            shareChannel?.invokeMethod("sharedArrived", null)
        }
    }

    private fun install(path: String) {
        val installer = packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        val id = installer.createSession(params)
        val session = installer.openSession(id)
        val file = File(path)
        file.inputStream().use { input ->
            session.openWrite("liyos", 0, file.length()).use { out ->
                input.copyTo(out)
                session.fsync(out)
            }
        }
        val intent = Intent(ACTION).setPackage(packageName)
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
        else PendingIntent.FLAG_UPDATE_CURRENT
        val pi = PendingIntent.getBroadcast(this, id, intent, flags)
        session.commit(pi.intentSender)
        session.close()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleShare(intent)
        val filter = IntentFilter(ACTION)
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(receiver, filter)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            val msg = NotificationChannel("mesajlar", "Mesajlar", NotificationManager.IMPORTANCE_HIGH)
            msg.description = "Yeni mesaj bildirimleri"
            nm.createNotificationChannel(msg)
            val call = NotificationChannel("aramalar", "Aramalar", NotificationManager.IMPORTANCE_HIGH)
            call.description = "Gelen arama bildirimleri"
            call.enableVibration(true)
            call.vibrationPattern = longArrayOf(0, 600, 400, 600, 400, 600)
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            call.setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE), attrs)
            nm.createNotificationChannel(call)
        }
    }
}
""")

(kt_dir / "CallForegroundService.kt").write_text("""package com.aileuygulama.liyos

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

class CallForegroundService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val video = intent?.getBooleanExtra("video", false) ?: false
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val nm = getSystemService(NotificationManager::class.java)
                nm.createNotificationChannel(
                    NotificationChannel("arama_surerken", "Arama sürüyor", NotificationManager.IMPORTANCE_LOW)
                )
            }
            val open = packageManager.getLaunchIntentForPackage(packageName)
            val pi = PendingIntent.getActivity(this, 0, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
                Notification.Builder(this, "arama_surerken") else Notification.Builder(this)
            var icon = resources.getIdentifier("ic_stat_liyos", "drawable", packageName)
            if (icon == 0) icon = applicationInfo.icon
            val n = b.setContentTitle("Liyos")
                .setContentText(if (video) "Görüntülü arama sürüyor" else "Sesli arama sürüyor")
                .setSmallIcon(icon)
                .setOngoing(true)
                .setContentIntent(pi)
                .build()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                var type = ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                if (video) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA
                startForeground(4242, n, type)
            } else {
                startForeground(4242, n)
            }
        } catch (e: Exception) {
        }
        return START_NOT_STICKY
    }
}
""")

print("Bildirim ayarları tamam")

# Sürüm numarası: derleme sayısı (otomatik güncelleme karşılaştırması için)
import os
run = os.environ.get("GITHUB_RUN_NUMBER")
if run:
    pub = root / "pubspec.yaml"
    t = pub.read_text()
    t = re.sub(r"(?m)^version:.*$", f"version: 1.0.{run}+{run}", t, count=1)
    pub.write_text(t)
    print("Sürüm:", run)

# Parmak izi penceresi (local_auth) için AppCompat teması
for st in (android / "app" / "src" / "main" / "res").glob("values*/styles.xml"):
    t = st.read_text()
    t2 = re.sub(r'parent="@android:style/Theme\.[A-Za-z.]*NoTitleBar"', 'parent="Theme.AppCompat.Light.NoActionBar"', t)
    if t2 != t:
        st.write_text(t2)
        print("Tema güncellendi:", st)
