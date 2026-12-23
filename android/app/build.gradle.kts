plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "dev.canata.smartir"
    compileSdk = 36

    defaultConfig {
        applicationId = "dev.canata.smartir"
        minSdk = 26
        targetSdk = 36
        testInstrumentationRunner = "dev.canata.smartir.IrProbe"
        versionCode = 1
        versionName = "1.0.0"
    }

    androidResources { localeFilters += listOf("en", "tr") }

    // Kod veritabani iPhone uygulamasiyla ortak (yalniz CC0 veri); kopyalanmaz.
    sourceSets["main"].assets.srcDir("../../apple/SmartIRApp/Databases")

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
        }
    }
    // Play'e ozel sifreli bagimlilik blogu APK'ya girmesin
    dependenciesInfo { includeInApk = false }
    buildFeatures { compose = true; buildConfig = true }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

kotlin { compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) } }

dependencies {
    implementation(platform("androidx.compose:compose-bom:2025.10.01"))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.activity:activity-compose:1.11.0")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.9.4")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.9.4")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20250517")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.10.2")
}
