plugins { id("com.android.application"); id("org.jetbrains.kotlin.android") }
android {
  namespace = "com.londia.app"
  compileSdk = 34
  defaultConfig { applicationId = "com.londia.app"; minSdk = 28; targetSdk = 34; versionCode = 500; versionName = "5.0" }
  signingConfigs { create("rel") { storeFile = file("londia.keystore"); storePassword = "londia2026"; keyAlias = "londia"; keyPassword = "londia2026" } }
  buildTypes { release { isMinifyEnabled = false; signingConfig = signingConfigs.getByName("rel") }; debug { signingConfig = signingConfigs.getByName("rel") } }
  compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
  kotlinOptions { jvmTarget = "17" }
  androidResources { noCompress += listOf("webp", "png", "ttf") }
}
