plugins {
    id("com.android.application")
}

android {
    namespace = "cn.campus.jiangjiang"
    compileSdk = 34
    defaultConfig {
        applicationId = "cn.campus.jiangjiang"
        minSdk = 24
        targetSdk = 34
        versionCode = 3
        versionName = "2.1.0"
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    implementation("androidx.webkit:webkit:1.10.0")
    implementation("androidx.core:core:1.13.1")
}
