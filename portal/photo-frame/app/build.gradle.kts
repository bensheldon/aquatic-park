plugins { id("com.android.application") }

android {
  namespace = "home.portal.frame"
  compileSdk = 36

  defaultConfig {
    applicationId = "home.portal.frame"
    minSdk = 29
    targetSdk = 36
    versionCode = 3
    versionName = "1.2"
  }

  compileOptions {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
  }
}

dependencies {
  implementation("com.google.zxing:core:3.5.3")
}
