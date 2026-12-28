"""Configure native Android FCM sonic branding after Flutter generates android/."""

from pathlib import Path
import re
import shutil

CHANNEL_ID = "desapay_sonic_notif_v2"
SOUND_NAME = "desapay_notif"

root = Path("android/app/src/main")
manifest = root / "AndroidManifest.xml"
if not manifest.is_file():
    raise SystemExit("AndroidManifest.xml tidak ditemukan; jalankan flutter create terlebih dahulu.")

source = manifest.read_text()
application = re.search(r"<application\\b[^>]*>", source)
if not application:
    raise SystemExit("Elemen <application> tidak ditemukan di AndroidManifest.xml.")

metadata = (
    f'        <meta-data android:name="com.google.firebase.messaging.default_notification_channel_id" '
    f'android:value="{CHANNEL_ID}" />'
)
if "com.google.firebase.messaging.default_notification_channel_id" in source:
    source = re.sub(
        r'\\s*<meta-data\\s+android:name="com.google.firebase.messaging.default_notification_channel_id"[^>]*/>',
        "\\n" + metadata,
        source,
    )
else:
    insert_at = application.end()
    source = source[:insert_at] + "\\n" + metadata + source[insert_at:]
manifest.write_text(source)

raw = root / "res" / "raw"
raw.mkdir(parents=True, exist_ok=True)
sound_source = Path("assets/sounds/desapay_notif_brand.mp3")
if not sound_source.is_file():
    raise SystemExit("Aset assets/sounds/desapay_notif_brand.mp3 tidak ditemukan.")
shutil.copyfile(sound_source, raw / f"{SOUND_NAME}.mp3")
(raw / "keep.xml").write_text(
    '<?xml version="1.0" encoding="utf-8"?>\\n'
    '<resources xmlns:tools="http://schemas.android.com/tools"\\n'
    f'    tools:keep="@raw/{SOUND_NAME}" />\\n'
)

kotlin_files = list((Path("android/app/src/main/kotlin")).rglob("MainActivity.kt"))
if len(kotlin_files) != 1:
    raise SystemExit(f"Harus ada tepat satu MainActivity.kt, ditemukan {len(kotlin_files)}.")
activity = kotlin_files[0]
kotlin = activity.read_text()
if "NotificationChannel(" not in kotlin:
    imports = [
        "import android.app.NotificationChannel",
        "import android.app.NotificationManager",
        "import android.media.AudioAttributes",
        "import android.net.Uri",
        "import android.os.Build",
        "import io.flutter.embedding.engine.FlutterEngine",
    ]
    package_match = re.search(r"^package [^\\n]+\\n", kotlin, re.M)
    if not package_match:
        raise SystemExit("Deklarasi package Kotlin tidak ditemukan.")
    missing = [item for item in imports if item not in kotlin]
    kotlin = kotlin[:package_match.end()] + "\\n".join(missing) + ("\\n" if missing else "") + kotlin[package_match.end():]

    class_pattern = r"class MainActivity\\s*:\\s*FlutterActivity\\s*\\(\\s*\\)\\s*"
    class_body = f"""class MainActivity : FlutterActivity() {{
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {{
        super.configureFlutterEngine(flutterEngine)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
            val soundUri = Uri.parse("android.resource://$packageName/raw/{SOUND_NAME}")
            val audioAttributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            val channel = NotificationChannel(
                "{CHANNEL_ID}",
                "Notifikasi DesaPay",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {{
                description = "Notifikasi transaksi dan informasi DesaPay"
                enableVibration(true)
                setSound(soundUri, audioAttributes)
            }}
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }}
    }}
}}
"""
    kotlin, count = re.subn(class_pattern, lambda _: class_body, kotlin)
    if count != 1:
        raise SystemExit("Template MainActivity Flutter tidak dikenali; channel suara tidak dipasang.")
    activity.write_text(kotlin)

print(f"Android FCM channel {CHANNEL_ID} memakai raw/{SOUND_NAME}.mp3")
