import glob
import os
import re

MANIFEST_PATH = "android/app/src/main/AndroidManifest.xml"
if not os.path.exists(MANIFEST_PATH):
    raise SystemExit(f"Manifest not found: {MANIFEST_PATH}")

xml = open(MANIFEST_PATH, encoding="utf-8").read()
xml = re.sub(r'android:label="[^"]*"', 'android:label="DeutschMeister Ultimate"', xml, count=1)

# Security hardening flags
if 'android:allowBackup=' not in xml:
    xml = xml.replace('<application', '<application\n        android:allowBackup="false"\n        android:usesCleartextTraffic="false"', 1)
else:
    xml = re.sub(r'android:allowBackup="[^"]*"', 'android:allowBackup="false"', xml, count=1)
    if 'android:usesCleartextTraffic=' not in xml:
        xml = xml.replace('<application', '<application\n        android:usesCleartextTraffic="false"', 1)

# Permissions. NOTE (store policy): USE_FULL_SCREEN_INTENT / showWhenLocked / turnScreenOn were
# intentionally REMOVED - Google Play restricts them to real calling & alarm apps. The teacher
# "call" reminder is a normal high-priority heads-up notification instead.
for perm in [
    "INTERNET",
    "RECORD_AUDIO",
    "POST_NOTIFICATIONS",
    "RECEIVE_BOOT_COMPLETED",
    "VIBRATE",
]:
    tag = f'    <uses-permission android:name="android.permission.{perm}"/>'
    if perm not in xml:
        xml = xml.replace("<application", tag + "\n    <application", 1)

# Defensive cleanup: make sure restricted full-screen / lock-screen flags never reach a store build.
xml = re.sub(r'\s*<uses-permission android:name="android\.permission\.USE_FULL_SCREEN_INTENT"\s*/>', '', xml)
xml = re.sub(r'\s+android:showWhenLocked="[^"]*"', '', xml)
xml = re.sub(r'\s+android:turnScreenOn="[^"]*"', '', xml)

# Register flutter_local_notifications receivers
receivers_xml = """        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>
            </intent-filter>
        </receiver>
    </application>"""

admob_meta = '        <meta-data android:name="com.google.android.gms.ads.APPLICATION_ID" android:value="ca-app-pub-6070741886134693~3474448677"/>\n'
if "com.google.android.gms.ads.APPLICATION_ID" not in xml:
    xml = xml.replace("    </application>", admob_meta + "    </application>", 1)

if "ScheduledNotificationReceiver" not in xml:
    xml = xml.replace("    </application>", receivers_xml, 1)

extra_queries = [
    ("android.intent.action.TTS_SERVICE", '        <intent><action android:name="android.intent.action.TTS_SERVICE" /></intent>\n'),
    ("android.speech.RecognitionService", '        <intent><action android:name="android.speech.RecognitionService" /></intent>\n'),
    ('android:scheme="mailto"', '        <intent><action android:name="android.intent.action.SENDTO" /><data android:scheme="mailto" /></intent>\n'),
    ('android:scheme="https"', '        <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="https" /></intent>\n'),
]
for needle, q in extra_queries:
    if needle not in xml:
        if "<queries>" in xml:
            xml = xml.replace("<queries>", "<queries>\n" + q, 1)
        else:
            xml = xml.replace("</manifest>", "    <queries>\n" + q + "    </queries>\n</manifest>", 1)

open(MANIFEST_PATH, "w", encoding="utf-8").write(xml)
print("Patched AndroidManifest.xml cleanly.")

# 1. Enable Core Library Desugaring in android/app/build.gradle.kts (or build.gradle) for flutter_local_notifications
app_kts = "android/app/build.gradle.kts"
app_groovy = "android/app/build.gradle"
if os.path.exists(app_kts):
    g = open(app_kts, encoding="utf-8").read()
    if "isCoreLibraryDesugaringEnabled" not in g:
        g = g.replace(
            "compileOptions {",
            "compileOptions {\n        isCoreLibraryDesugaringEnabled = true",
            1,
        )
    if "desugar_jdk_libs" not in g:
        g += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
    open(app_kts, "w", encoding="utf-8").write(g)
    print("Patched android/app/build.gradle.kts with coreLibraryDesugaring.")
elif os.path.exists(app_groovy):
    g = open(app_groovy, encoding="utf-8").read()
    if "coreLibraryDesugaringEnabled" not in g:
        g = g.replace(
            "compileOptions {",
            "compileOptions {\n        coreLibraryDesugaringEnabled true",
            1,
        )
    if "desugar_jdk_libs" not in g:
        g += "\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'\n}\n"
    open(app_groovy, "w", encoding="utf-8").write(g)
    print("Patched android/app/build.gradle with coreLibraryDesugaring.")

# 2. Directly bump compileSdk 34 -> 36 in cached file_picker Android plugin build.gradle
pub_cache = os.environ.get("PUB_CACHE") or os.path.expanduser("~/.pub-cache")
candidates = glob.glob(os.path.join(pub_cache, "hosted", "pub.dev", "file_picker-*", "android", "build.gradle*"))
for gpath in candidates:
    txt = open(gpath, encoding="utf-8").read()
    new_txt = re.sub(r'compileSdk(?:Version)?\s*=?\s*3[0-5]\b', 'compileSdk 36', txt)
    if new_txt != txt:
        open(gpath, "w", encoding="utf-8").write(new_txt)
        print(f"Patched {gpath} to compileSdk 36.")

# 3. Disable lintVital tasks on Android release to avoid Java 17 List.removeLast() crash
kts_path = "android/build.gradle.kts"
groovy_path = "android/build.gradle"
if os.path.exists(kts_path):
    kts = open(kts_path, encoding="utf-8").read()
    if "lintVital" not in kts:
        kts += """
gradle.projectsEvaluated {
    allprojects {
        tasks.matching { it.name.contains("lintVital", ignoreCase = true) }.configureEach {
            enabled = false
        }
    }
}
"""
        open(kts_path, "w", encoding="utf-8").write(kts)
        print("Patched android/build.gradle.kts to disable lintVital tasks.")
elif os.path.exists(groovy_path):
    gr = open(groovy_path, encoding="utf-8").read()
    if "lintVital" not in gr:
        gr += """
gradle.projectsEvaluated {
    allprojects {
        tasks.matching { it.name.toLowerCase().contains("lintvital") }.configureEach {
            enabled = false
        }
    }
}
"""
        open(groovy_path, "w", encoding="utf-8").write(gr)
        print("Patched android/build.gradle to disable lintVital tasks.")

# 4. Protect flutter_local_notifications & Gson from R8/ProGuard stripping in Release APK (prevents scheduled notification crash!)
pg_path = "android/app/proguard-rules.pro"
pg_rules = """-keep class com.dexterous.** { *; }
-keep class com.google.gson.** { *; }
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken
-keepattributes Signature,InnerClasses,EnclosingMethod
-keep class androidx.work.impl.WorkDatabase_Impl { <init>(); }
-keep public class com.google.android.gms.ads.** { public *; }
-keep class com.unity3d.** { *; }
"""
with open(pg_path, "w", encoding="utf-8") as f:
    f.write(pg_rules)
print("Wrote android/app/proguard-rules.pro cleanly.")

keep_dir = "android/app/src/main/res/raw"
os.makedirs(keep_dir, exist_ok=True)
with open(os.path.join(keep_dir, "keep.xml"), "w", encoding="utf-8") as f:
    f.write('<?xml version="1.0" encoding="utf-8"?>\n<resources xmlns:tools="http://schemas.android.com/tools" tools:keep="@mipmap/ic_launcher,@drawable/*" />\n')
print("Wrote android/app/src/main/res/raw/keep.xml cleanly.")

if os.path.exists(app_kts):
    g = open(app_kts, encoding="utf-8").read()
    if "proguard-rules.pro" not in g and "buildTypes {" in g:
        if 'getByName("release") {' in g:
            g = g.replace(
                'getByName("release") {',
                'getByName("release") {\n            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")',
                1,
            )
        elif 'release {' in g:
            g = g.replace(
                'release {',
                'release {\n            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")',
                1,
            )
        open(app_kts, "w", encoding="utf-8").write(g)
        print("Wired proguard-rules.pro into android/app/build.gradle.kts.")

    # Wire persistent Release Keystore signing if android/key.properties was decoded from Secrets
    if os.path.exists("android/key.properties") and os.path.exists("android/app/upload-keystore.jks"):
        g = open(app_kts, encoding="utf-8").read()
        if "keystoreProperties" not in g:
            header_imports = "import java.util.Properties\nimport java.io.FileInputStream\n"
            props_loader = """
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}
"""
            g = header_imports + g
            g = g.replace("android {", props_loader + "\nandroid {\n    signingConfigs {\n        create(\"release\") {\n            keyAlias = keystoreProperties.getProperty(\"keyAlias\")\n            keyPassword = keystoreProperties.getProperty(\"keyPassword\")\n            storeFile = file(keystoreProperties.getProperty(\"storeFile\"))\n            storePassword = keystoreProperties.getProperty(\"storePassword\")\n        }\n    }", 1)
            g = g.replace('signingConfig = signingConfigs.getByName("debug")', 'signingConfig = signingConfigs.getByName("release")')
            open(app_kts, "w", encoding="utf-8").write(g)
            print("Wired persistent Release Keystore into android/app/build.gradle.kts.")
elif os.path.exists(app_groovy):
    g = open(app_groovy, encoding="utf-8").read()
    if "proguard-rules.pro" not in g and "release {" in g:
        g = g.replace(
            "release {",
            "release {\n            proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'",
            1,
        )
        open(app_groovy, "w", encoding="utf-8").write(g)
        print("Wired proguard-rules.pro into android/app/build.gradle.")
