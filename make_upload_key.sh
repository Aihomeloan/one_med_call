#!/bin/bash
cd "$(dirname "$0")/android" || exit 1
KS="$HOME/DevDrive/Android keystore/onemedcall-upload.jks"
[ -e "$KS" ] && { echo "Keystore already exists, stopping."; exit 1; }
read -s -p "Pick a keystore password, 8+ characters (save it in your password manager): " PW; echo
read -s -p "Type it again: " PW2; echo
if [ "$PW" != "$PW2" ] || [ ${#PW} -lt 8 ]; then echo "Passwords did not match or too short, stopping."; exit 1; fi
keytool -genkeypair -storetype PKCS12 -keystore "$KS" -alias upload -keyalg RSA -keysize 2048 -validity 10000 -storepass "$PW" -keypass "$PW" -dname "CN=GoldenApexApps LLC, O=GoldenApexApps LLC, L=Newcastle, ST=California, C=US" >/dev/null 2>&1 || { echo "keytool failed"; exit 1; }
printf 'storePassword=%s\nkeyPassword=%s\nkeyAlias=upload\nstoreFile=%s\n' "$PW" "$PW" "$KS" > key.properties
unset PW PW2
cat > app/build.gradle.kts <<'EOF'
import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.goldenapexapps.one_med_call"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.goldenapexapps.onemedcall"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String
            keyPassword = keystoreProperties["keyPassword"] as String
            storeFile = file(keystoreProperties["storeFile"] as String)
            storePassword = keystoreProperties["storePassword"] as String
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
EOF
cd .. && flutter build appbundle --release --dart-define-from-file=dart_defines.json && keytool -printcert -jarfile build/app/outputs/bundle/release/app-release.aab | grep Owner
