package com.deckfall.game

import android.annotation.SuppressLint
import android.app.Activity
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import android.webkit.WebChromeClient
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient

/// DECKFALL: the HTML game running fullscreen and offline in a WebView
class MainActivity : Activity() {
  private lateinit var web: WebView
  private var lastBack = 0L

  @SuppressLint("SetJavaScriptEnabled")
  override fun onCreate(b: Bundle?) {
    super.onCreate(b)
    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    if (Build.VERSION.SDK_INT >= 28) window.attributes.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
    web = WebView(this)
    web.setBackgroundColor(Color.BLACK)
    with(web.settings) {
      javaScriptEnabled = true
      domStorageEnabled = true          // saves (localStorage)
      databaseEnabled = true
      mediaPlaybackRequiresUserGesture = false
      allowFileAccess = true
      @Suppress("DEPRECATION") allowFileAccessFromFileURLs = true
      cacheMode = WebSettings.LOAD_DEFAULT
      setSupportZoom(false); builtInZoomControls = false; displayZoomControls = false
      useWideViewPort = true; loadWithOverviewMode = true
    }
    web.isVerticalScrollBarEnabled = false; web.isHorizontalScrollBarEnabled = false
    web.overScrollMode = View.OVER_SCROLL_NEVER
    web.webViewClient = WebViewClient()
    web.webChromeClient = WebChromeClient()
    setContentView(web)
    if (b != null) web.restoreState(b) else web.loadUrl("file:///android_asset/index.html")
    immersive()
  }
  @Suppress("DEPRECATION")
  private fun immersive() {
    if (Build.VERSION.SDK_INT >= 30) {
      window.setDecorFitsSystemWindows(false)
      window.insetsController?.let { it.hide(WindowInsets.Type.systemBars()); it.systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE }
    } else {
      window.decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY or View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or
        View.SYSTEM_UI_FLAG_LAYOUT_STABLE or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
    }
  }
  override fun onWindowFocusChanged(f: Boolean) { super.onWindowFocusChanged(f); if (f) immersive() }
  override fun onSaveInstanceState(o: Bundle) { super.onSaveInstanceState(o); web.saveState(o) }
  override fun onPause() { super.onPause(); web.onPause(); web.evaluateJavascript("document.dispatchEvent(new Event('visibilitychange'))", null) }
  override fun onResume() { super.onResume(); web.onResume(); immersive() }
  override fun onDestroy() { web.destroy(); super.onDestroy() }
  /// back = Escape (pause menu); press back twice quickly to leave the game
  @Deprecated("Deprecated in Java")
  @Suppress("DEPRECATION")
  override fun onBackPressed() {
    val now = System.currentTimeMillis()
    if (now - lastBack < 1500) { super.onBackPressed(); return }
    lastBack = now
    web.evaluateJavascript("['keydown','keyup'].forEach(t=>{const e=new KeyboardEvent(t,{key:'Escape',code:'Escape',keyCode:27,which:27,bubbles:true});window.dispatchEvent(e);document.dispatchEvent(e)})", null)
  }
}
