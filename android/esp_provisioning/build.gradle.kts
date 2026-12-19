// Espressif's esp-idf-provisioning-android, built from source.
// Upstream: https://github.com/espressif/esp-idf-provisioning-android
// commit dfd3ce489b0881f0a8cedbccc9a9b1ea6f9b8a90 (Apache License 2.0, see LICENSE).
// Kept: BLE transport, Security 0/1/2 sessions, Wi-Fi scan and config.
// Left out: QR / camera scanning and the device scanner (the app scans itself).
// The protobuf classes in src/main/java/espressif were generated from proto/
// with protoc 3.25.5 (--java_out=lite) so the build needs no protoc plugin.
plugins {
    id("com.android.library")
}

android {
    namespace = "com.espressif.provisioning"
    compileSdk = 36

    defaultConfig {
        minSdk = 24
        consumerProguardFiles("consumer-rules.pro")
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    implementation("androidx.annotation:annotation:1.9.1")
    api("org.greenrobot:eventbus:3.3.1")
    api("com.google.protobuf:protobuf-javalite:3.25.5")
    implementation("com.google.crypto.tink:tink-android:1.12.0")
}
