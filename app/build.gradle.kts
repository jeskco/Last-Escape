plugins { id("com.android.application"); id("org.jetbrains.kotlin.android") }
android {
  namespace = "com.deckfall.game"
  compileSdk = 34
  defaultConfig { applicationId = "com.deckfall.game"; minSdk = 26; targetSdk = 34; versionCode = 1; versionName = "1.0" }
  signingConfigs { create("rel") { storeFile = file("deckfall.keystore"); storePassword = "deckfall2026"; keyAlias = "deckfall"; keyPassword = "deckfall2026" } }
  buildTypes { release { isMinifyEnabled = false; signingConfig = signingConfigs.getByName("rel") } }
  compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
  kotlinOptions { jvmTarget = "17" }
  androidResources { noCompress += listOf("woff2") }
}
