// ===== shell: wordmark, splash, root tab pager, settings card, activity =====
package com.londia.app

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.MotionEvent
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import kotlin.math.*

var ROOT: Root? = null
var ACT: MainActivity? = null
const val kLogoRatio = 345.0 / 1100.0
const val kWordRatio = 2.8350515463917527

/// two-tone wordmark (ink letters + accent i)
fun Lockup(): UV {
  val c = UV()
  for ((n, t) in listOf("logo_ink.png" to cInk(), "logo_red.png" to cRed())) { val iv = UImg(BundleImg(n)); iv.tint = t; iv.touchable = false; iv.tagI = 1; c.add(iv) }
  return c
}
class LockupView : UV() { init { val l = Lockup(); for (v in l.subs) add(v) }; override fun layoutSubviews() { for (v in subs) v.frame = bounds } }
fun WhiteWordmark(): UImg { val wm = UImg(BundleImg("logo_word.png")); wm.tint = WHITE; wm.touchable = false; return wm }

// ---------- first-launch splash ----------
class SplashView : UPan() {
  var go: (() -> Unit)? = null
  val wm = WhiteWordmark(); val hint = Cap("Swipe up to discover", 10.0, WHITE, CENTER); val chev = ULabel()
  init {
    bg = cRed(); clips = true; anyDirection = true; add(wm); add(hint)
    chev.text = "⌃"; chev.face = android.graphics.Typeface.create(android.graphics.Typeface.DEFAULT, 300, false); chev.size = 22.0; chev.color = WHITE; chev.align = CENTER; chev.touchable = false; add(chev)
    hint.al = 0.0; chev.al = 0.0
    shouldBegin = { _, _ -> true }
    onPan = { st, _, ty, _, vy ->
      val H = bounds.h; val t = min(0.0, ty)
      when (st) {
        St.BEGAN, St.CHANGED -> noAnim { tf = Tf.t(0, t) }
        else -> if (t < -H * 0.18 || vy < -700) anim(0.32, curve = Curves.easeOut, done = { go?.invoke() }) { tf = Tf.t(0, -H) } else spring(0.5, 0.75) { tf = Tf.identity }
      }
    }
    onTap = { anim(0.18, done = { spring(0.5, 0.6) { tf = Tf.identity } }) { tf = Tf.t(0, -34) } }
  }
  private var started = false
  override fun layoutSubviews() {
    val w = bounds.w; val h = bounds.h; val B = ROOT?.safeB ?: 0.0; val lw = 204.0; val lh = lw / kWordRatio
    wm.frame = F((w - lw) / 2, h / 2 - lh / 2, lw, lh); hint.frame = F(0, h - B - 56, w, 16); chev.frame = F(0, h - B - 92, w, 28)
    if (!started && isAttachedToWindow) { started = true; anim(0.7, delay = 1.7, curve = Curves.easeOut, done = { anim(0.9, delay = 0.1, repeat = true) { chev.tf = Tf.t(0, -9); chev.al = 0.4 } }) { hint.al = 1.0; chev.al = 1.0 } }
  }
}

private var sLastTouch = 0.0
private var sIdleUp = false
private var sSplashUp = false

// ---------- root ----------
class Root : UV() {
  var safeT = 24.0; var safeB = 0.0
  var setCard: UV? = null; var setHost: SettingsHost? = null; var setOpenTop = 0.0
  val top = UV(); var lockup: UV = LockupView(); val pager = UScroll(true); var screens: List<SettingsHost> = emptyList()
  val tabBar = UV(); val tabBtns = ArrayList<UV>(); val tabIcons = ArrayList<ULabel>(); val tabLbls = ArrayList<ULabel>()
  var badges = listOf(ULabel(), ULabel(), ULabel()); var curTab = 0; var launched = false
  val overlays = ArrayList<UV>()
  val topLayers = ArrayList<UV>() // splash + idle flash: always above everything
  val nTabs = 5
  private val idleTicker = object : Runnable { override fun run() { idleTick(); MAIN.postDelayed(this, 20000) } }
  init {
    ROOT = this; buildAll()
    Bus.on(this, kChange) { reloadAll() }
    Bus.on(this, kRebuild) { buildAll(); setNeedsLayout() }
    Bus.on(this, kOpenItem) { o -> val iid = o as? String ?: return@on; goTab(0, false); (screens.firstOrNull() as? FeedView)?.showItem(iid) }
    Bus.on(this, kOpenSettings) { openSettings() }
    Bus.on(this, kCloseSettings) { closeSettings() }
    Bus.on(this, kGoTab) { o -> goTab((o as? Int) ?: 0, false) }
    Bus.on(this, "LDTheme") { themeChanged() }
    if (UDBool("ld_welcomed")) post { showIdle() } else post { showSplash() }
  }
  fun buildAll() {
    for (v in subs) if (v !== setCard && !overlays.contains(v) && !topLayers.contains(v)) v.removeFromSuperview()
    bg = cBG(); if (gSeason.isNotEmpty()) BundleImg("art_$gSeason.png")?.let { val a = UImg(it); a.fill = true; a.touchable = false; a.al = if (isDark) 0.6 else 0.085; a.tagI = 77; insert(a, 0) }
    add(top); top.clearSubs()
    lockup = LockupView(); lockup.onTap = { logoTap() }; top.add(lockup)
    pager.paging = true; pager.onScroll = { pagerScrolled() }; pager.clearSubs(); add(pager)
    screens = listOf(FeedView(), IndexView(), DropsView(), SavedView(), BagView())
    for (s in screens) pager.add(s.view)
    tabBar.clearSubs(); tabBar.bg = null; add(tabBar)
    tabBtns.clear(); tabIcons.clear(); tabLbls.clear()
    for (i in 0 until nTabs) {
      val b = UV(); b.onTap = { tabTap(i) }; tabBar.add(b); tabBtns.add(b)
      val iv = ULabel(); iv.align = CENTER; iv.touchable = false; b.add(iv); tabIcons.add(iv)
      val l = ULabel(); l.align = CENTER; l.touchable = false; b.add(l); tabLbls.add(l)
    }
    badges = listOf(ULabel(), ULabel(), ULabel())
    for (b in badges) { b.bg = cRed(); b.color = WHITE; b.face = FONT_HEAVY; b.size = 9.0; b.align = CENTER; b.corner = 8.0; b.clips = true; b.touchable = false; tabBar.add(b) }
    styleTabs(curTab); updateBadges(); setCard?.let { front(it) }; for (o in overlays) front(o); for (o in topLayers) front(o)
    ACT?.statusBar(sSplashUp || isDark)
  }
  fun themeChanged() {
    val wasOpen = setCard != null; val t = curTab
    setCard?.let { it.parent?.let { p -> (p as? UV)?.removeFromSuperview() } }; setCard = null; setHost = null
    ResolveDark(); buildAll(); curTab = t; pager.scrollEnabled = true; setNeedsLayout(); layoutIfNeeded()
    for (o in overlays.toList()) { o.removeFromSuperview(); overlays.remove(o) }
    if (wasOpen) post { openSettings(false) }
    Changed()
  }
  fun logoTap() { Hap(1); if (setCard != null) closeSettings() else openSettings() }
  fun openSettings(animated: Boolean = true) {
    if (setCard != null) return
    if (curTab == 0 && (screens[0] as? FeedView)?.exOpen == true) return
    if (curTab == 1 && (screens[1] as? IndexView)?.ex == true) return
    if (curTab < screens.size) openSettingsInHost(screens[curTab], animated)
  }
  fun openSettingsInHost(host: SettingsHost, animated: Boolean) {
    val hv = host.view
    val cr: Fr = when (curTab) {
      0 -> { val fv = host as? FeedView ?: return; val card = fv.card ?: return; val r = Fr(card.frame.x + fv.hd.frame.x, card.frame.y + fv.hd.frame.y, card.frame.w, card.frame.h); Fr(r.x, r.y, r.w, r.h - fv.bottomInset) }
      1 -> F(0, 0, hv.bounds.w, hv.bounds.h - host.bottomInset)
      else -> F(0, 8, hv.bounds.w, hv.bounds.h - 8 - host.bottomInset)
    }
    setOpenTop = cr.y
    val cw = UPan(); cw.tagI = 991; cw.frame = cr; cw.clips = true; cw.anyDirection = true; hv.add(cw)
    val ct = UV(); ct.frame = F(0, 0, cr.w, cr.h); ct.bg = cPanel(); ct.clips = true; ct.corner = 34.0; ct.topCornersOnly = true
    val stn = UV(); stn.frame = ct.bounds; stn.bg = cTint(); stn.touchable = false; ct.add(stn)
    val pv = ProfileView(); pv.frame = ct.bounds; pv.al = 0.0; ct.add(pv); cw.add(ct)
    cw.shouldBegin = { dx, dy -> abs(dy) > abs(dx) }
    cw.onPan = { st, _, ty, _, vy -> settingsPan(st, ty, vy) }
    setCard = ct; setHost = host; pager.scrollEnabled = false
    if (!animated) { noAnim { host.settingsMode(true) }; host.settingsMode(true); pv.al = 1.0; return }
    host.settingsMode(true)
    noAnim { ct.tf = Tf.t(0, cr.h * 0.5) }
    post {
      spring(0.62, 0.92) { ct.tf = Tf.identity }
      anim(0.5, delay = 0.12, curve = Curves.easeOut) { pv.al = 1.0 }
    }
  }
  fun settingsPan(st: UPan.St, ty: Double, vy: Double) {
    val ct = setCard ?: return; val host = setHost ?: return; val hv = host.view
    when (st) {
      UPan.St.BEGAN -> { host.settingsRestore(); (ct.parent as? UV)?.let { hv.front(it) }; if (curTab == 0) (host as? FeedView)?.let { fv -> fv.chips.forEach { it.al = 0.0 }; fv.dot.al = 0.0 } }
      UPan.St.CHANGED -> {
        val maxDown = hv.bounds.h - setOpenTop + 40; val dy = min(max(0.0, ty), maxDown)
        noAnim { ct.tf = Tf.t(0, dy) }
        if (curTab == 0) (host as? FeedView)?.let { fv -> val p = min(1.0, dy / max(1.0, maxDown)); fv.chips.forEach { it.al = p }; fv.dot.al = p }
      }
      else -> if (st == UPan.St.ENDED && (ty > 90 || vy > 700)) { Hap(1); closeSettingsInHost() } else { host.settingsMode(true); spring(0.42, 0.86) { ct.tf = Tf.identity } }
    }
  }
  fun closeSettings() { if (setHost != null) closeSettingsInHost() }
  fun closeSettingsInHost() {
    val ct = setCard ?: return; val host = setHost ?: return
    val cw = ct.parent as? UV; val down = host.view.bounds.h - setOpenTop + 40
    setCard = null; setHost = null; pager.scrollEnabled = true
    host.settingsMode(false)
    anim(0.4, curve = Curves.easeIn) { ct.tf = Tf.t(0, down) }
    after(0.41) { cw?.removeFromSuperview() }
  }
  fun tabTap(i: Int) { if (setCard != null) closeSettings(); if (i != curTab) Hap(1); goTab(i, true) }
  fun goTab(i0: Int, a: Boolean) { val i = max(0, min(nTabs - 1, i0)); curTab = i; pager.setOffset(i * pager.frame.w, a); styleTabs(i) }
  fun styleTabs(sel: Int) {
    val names = listOf("house", "text.alignleft", "drop", "heart", "bag"); val fills = listOf("house.fill", "text.alignleft", "drop.fill", "heart.fill", "bag.fill"); val lb = listOf("Shop", "Index", "Drops", "Saved", "Bag")
    top.bg = cPanel()
    for (i in 0 until min(nTabs, tabIcons.size)) {
      val on = i == sel; val c = if (on) cInk() else cMute()
      SetSym(tabIcons[i], if (on) fills[i] else names[i], 19.0, c)
      val l = tabLbls[i]; l.text = lb[i].uppercase(); l.face = FONT_DISP; l.size = 11.5; l.color = c; l.kern = 1.2 / 11.5
    }
  }
  fun updateBadges() {
    val ns = listOf(gSaved.size, BagCount(), RemCount())
    for (k in 0 until 3) { badges[k].hidden = ns[k] == 0; badges[k].text = "${ns[k]}" }; layoutBadges()
  }
  fun layoutBadges() {
    if (tabBtns.size != nTabs) return
    for ((k, l) in badges.withIndex()) { val btn = tabBtns[if (k == 0) 3 else if (k == 1) 4 else 2]; val w = mx(16, l.textWidth() + 8); l.frame = F(btn.frame.x + btn.frame.w / 2 + 4, 8, w, 16) }
  }
  fun reloadAll() { screens.forEach { it.reload() }; updateBadges() }
  override fun layoutSubviews() {
    val W = bounds.w; val H = bounds.h; val T = safeT; val B = safeB
    val topH = T + 56; val tabH = 56 + B
    withTag(77)?.frame = bounds
    top.frame = F(0, 0, W, topH); lockup.frame = F((W - 172) / 2, T + (56 - 172 * kLogoRatio) / 2 + 1, 172, 172 * kLogoRatio)
    pager.frame = F(0, topH, W, H - topH); pager.contentW = W * nTabs
    for ((i, s) in screens.withIndex()) { s.bottomInset = tabH; s.view.setNeedsLayout(); s.view.frame = F(i * W, 0, W, H - topH) }
    pager.setOffset(curTab * W)
    tabBar.frame = F(0, H - tabH, W, tabH); val bw = W / nTabs
    for (i in tabBtns.indices) { tabBtns[i].frame = F(i * bw, 0, bw, 56); tabIcons[i].frame = F(0, 9, bw, 24); tabLbls[i].frame = F(0, 34, bw, 16) }
    front(tabBar); layoutBadges()
    for (o in overlays) { o.frame = bounds; front(o) }
    for (o in topLayers) { o.frame = bounds; front(o) }
  }
  fun pagerScrolled() {
    val w = pager.frame.w; if (w < 1) return
    val t = max(0, min(nTabs - 1, (pager.offX / w).roundToInt()))
    if (t != curTab) { curTab = t; styleTabs(t); Hap(1) }
  }
  // overlays (modal sheets)
  fun present(v: UV) {
    overlays.add(v); add(v); noAnim { v.frame = bounds; v.tf = Tf.t(0, bounds.h) }
    post { spring(0.5, 0.92) { v.tf = Tf.identity } }
  }
  fun dismiss(v: UV, animated: Boolean) {
    overlays.remove(v)
    if (!animated) { v.removeFromSuperview(); return }
    anim(0.28, curve = Curves.easeIn, done = { v.removeFromSuperview(); v.tf = Tf.identity }) { v.tf = Tf.t(0, bounds.h) }
  }
  fun dismissAll(animated: Boolean) { for (o in overlays.toList()) dismiss(o, animated) }
  fun setKeyboard(h: Double) { for (o in overlays) (o as? SheetView)?.keyboard = h }
  fun handleBack(): Boolean {
    overlays.lastOrNull()?.let { HideKeyboard(it); dismiss(it, true); return true }
    if (sSplashUp) return false
    if (setCard != null) { closeSettings(); return true }
    (screens.getOrNull(curTab) as? FeedView)?.let { if (it.exOpen) { it.toggleEx(); return true } }
    (screens.getOrNull(curTab) as? IndexView)?.let { if (it.ex) { it.expandTo(false); return true } }
    if (curTab != 0) { goTab(0, true); return true }
    return false
  }
  // idle + splash
  override fun dispatchTouchEvent(e: MotionEvent): Boolean { if (e.actionMasked == MotionEvent.ACTION_DOWN) sLastTouch = NowSec(); return super.dispatchTouchEvent(e) }
  override fun onAttachedToWindow() {
    super.onAttachedToWindow(); if (launched) return; launched = true
    sLastTouch = NowSec(); MAIN.postDelayed(idleTicker, 20000); Stamp()
  }
  fun showSplash() {
    sSplashUp = true; ACT?.statusBar(true)
    val sp = SplashView(); add(sp); topLayers.add(sp); noAnim { sp.frame = bounds }; front(sp)
    sp.go = {
      Hap(2); UDSetBool("ld_welcomed", true); Stamp()
      anim(0.5, done = { sp.removeFromSuperview(); topLayers.remove(sp); sSplashUp = false; ACT?.statusBar(isDark) }) { sp.al = 0.0 }
    }
  }
  private fun overlaysFront(v: UV) { front(v) }
  fun maybeWelcomeBack() { val last = UDDouble("ld_last"); if (last > 0 && NowSec() - last > 600) showIdle(); Stamp() }
  /// brief red wordmark flash shown on launch and after 10 idle minutes
  fun showIdle() {
    if (sIdleUp || sSplashUp) return; sIdleUp = true; sSplashUp = true; sLastTouch = NowSec(); ACT?.statusBar(true)
    dismissAll(false)
    val v = UV(); v.bg = cRed(); add(v); topLayers.add(v); front(v); val wm = WhiteWordmark(); v.add(wm)
    val W = bounds.w; val H = bounds.h; val lw = 204.0; val lh = lw / kWordRatio
    noAnim { v.frame = bounds; wm.frame = F((W - lw) / 2, H / 2 - lh / 2, lw, lh) }
    post { anim(0.3, delay = 0.45, done = { v.removeFromSuperview(); topLayers.remove(v); sIdleUp = false; sSplashUp = false; ACT?.statusBar(isDark) }) { v.al = 0.0; wm.tf = Tf.s(1.06) } }
  }
  fun idleTick() { if (!launched || sIdleUp || sSplashUp) return; if (NowSec() - sLastTouch > 600) showIdle() }
  fun appBecameActive() { if (launched) maybeWelcomeBack() }
}

// ---------- activity ----------
class MainActivity : Activity() {
  var root: Root? = null
  private var askedNotes = false
  @Suppress("DEPRECATION")
  override fun onCreate(b: Bundle?) {
    super.onCreate(b)
    APP = applicationContext; DENS = resources.displayMetrics.density; ACT = this
    window.statusBarColor = Color.TRANSPARENT; window.navigationBarColor = Color.TRANSPARENT
    if (Build.VERSION.SDK_INT >= 30) window.setDecorFitsSystemWindows(false)
    else { window.decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_LAYOUT_STABLE or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION }
    if (Build.VERSION.SDK_INT >= 28) window.attributes.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
    BootData()
    onNeedNotePermission = { askNotes() }
    val r = Root(); root = r; setContentView(r)
    r.setOnApplyWindowInsetsListener { v, ins ->
      if (Build.VERSION.SDK_INT >= 30) {
        val sys = ins.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout()); val ime = ins.getInsets(WindowInsets.Type.ime())
        r.safeT = max(sys.top / DENS.toDouble(), 20.0); r.safeB = sys.bottom / DENS.toDouble(); r.setKeyboard(max(0.0, (ime.bottom - sys.bottom) / DENS.toDouble()))
      } else { r.safeT = max(ins.systemWindowInsetTop / DENS.toDouble(), 20.0); r.safeB = ins.systemWindowInsetBottom / DENS.toDouble() }
      r.setNeedsLayout(); ins
    }
    statusBar(isDark)
  }
  @Suppress("DEPRECATION")
  fun statusBar(lightIcons: Boolean) {
    if (window.peekDecorView() == null) return
    if (Build.VERSION.SDK_INT >= 30) {
      val c = window.insetsController ?: return
      val m = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS or WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS
      c.setSystemBarsAppearance(if (lightIcons) 0 else m, m)
    } else {
      val f = window.decorView.systemUiVisibility
      window.decorView.systemUiVisibility = if (lightIcons) f and View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR.inv() else f or View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR
    }
  }
  fun askNotes() {
    if (askedNotes || Build.VERSION.SDK_INT < 33) return
    if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) return
    askedNotes = true; requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7)
  }
  override fun onResume() { super.onResume(); root?.appBecameActive(); SyncCatalog() }
  override fun onPause() { super.onPause(); Stamp() }
  @Deprecated("Deprecated in Java")
  @Suppress("DEPRECATION")
  override fun onBackPressed() { if (root?.handleBack() != true) super.onBackPressed() }
  override fun onConfigurationChanged(c: Configuration) {
    super.onConfigurationChanged(c)
    if (gTheme == "auto") { val was = isDark; ResolveDark(); if (was != isDark) root?.themeChanged() }
  }
}
