"""Atur applicationId dan signing rilis pada folder android/ hasil `flutter create`."""
import os
import re
from pathlib import Path

gradle = Path("android/app/build.gradle.kts")
source = gradle.read_text()

app_id = os.environ.get("ANDROID_APPLICATION_ID", "").strip()
if app_id:
    if not re.fullmatch(r"[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+", app_id):
        raise SystemExit("ANDROID_APPLICATION_ID tidak valid")
    source, count = re.subn(r'applicationId\s*=\s*"[^"]+"', f'applicationId = "{app_id}"', source)
    if count != 1:
        raise SystemExit("applicationId tidak ditemukan")

if os.environ.get("ANDROID_KEYSTORE_PATH"):
    signing = """    signingConfigs {
        create("release") {
            storeFile = file(System.getenv("ANDROID_KEYSTORE_PATH"))
            storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
            keyAlias = System.getenv("ANDROID_KEY_ALIAS")
            keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
        }
    }

    buildTypes {"""
    source, count = re.subn(r"^    buildTypes \{", lambda _: signing, source, count=1, flags=re.M)
    debug = 'signingConfigs.getByName("debug")'
    if count != 1 or debug not in source:
        raise SystemExit("Template Gradle berubah; signing rilis gagal dipasang")
    source = source.replace(debug, 'signingConfigs.getByName("release")')
else:
    print("::warning::Keystore belum diisi; APK memakai kunci debug dan TIDAK layak distribusi")

gradle.write_text(source)
