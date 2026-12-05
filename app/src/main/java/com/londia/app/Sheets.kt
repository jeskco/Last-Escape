// ===== sheets: open item, auth, profile/settings =====
package com.londia.app

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Typeface
import android.text.InputType
import android.util.TypedValue
import android.view.Gravity
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import kotlin.math.*

fun CircleBtn(sym: String, tap: () -> Unit): UBtn { val b = IconBtn(sym, 16.0, cInk(), tap); b.bg = cSoft(); b.corner = 22.0; b.clips = true; return b }

// ---------- open item: jump to the Feed and expand its card ----------
fun OpenItem(it: Item?) {
  val item = it ?: return
  val root = ROOT ?: return
  if (root.overlays.isNotEmpty()) root.dismissAll(false)
  Bus.post(kOpenItem, item.iid)
}

/// a native text field inside a UV frame
class UField(ph: String) : UV() {
  val et = EditText(APP)
  init {
    et.background = null; et.setPadding(ipx(16.0), 0, ipx(16.0), 0); et.gravity = Gravity.CENTER_VERTICAL; et.isSingleLine = true
    et.typeface = FONT_SEMI; et.setTextSize(TypedValue.COMPLEX_UNIT_PX, px(16.0)); et.setTextColor(cInk()); et.setHintTextColor(cMute()); et.hint = ph
    addView(et); bg = cSoft(); corner = 14.0; clips = true
  }
  var text: String get() = et.text.toString(); set(v) { et.setText(v) }
}
fun HideKeyboard(v: android.view.View) { (APP.getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager).hideSoftInputFromWindow(v.windowToken, 0) }

/// full-screen sheet that slides up over the app and can be pulled down to dismiss (EdgeBackVC)
open class SheetView : UPan() {
  var keyboard = 0.0; set(v) { field = v; setNeedsLayout() }
  open fun scrollAtTop(): Boolean = true
  init {
    bg = cBG(); anyDirection = true
    shouldBegin = { dx, dy -> dy > 0 && abs(dy) > abs(dx) * 1.3 && scrollAtTop() }
    onPan = { st, _, ty, _, vy ->
      val t = max(0.0, ty)
      when (st) {
        St.BEGAN, St.CHANGED -> noAnim { tf = Tf.t(0, t * 0.95) }
        St.ENDED, St.CANCELLED -> if (st == St.ENDED && (t > 130 || vy > 900)) { Hap(1); HideKeyboard(this); ROOT?.dismiss(this, true) } else spring(0.3, 0.85) { tf = Tf.identity }
      }
    }
  }
}

// ---------- auth ----------
class AuthView(var signup: Boolean) : SheetView() {
  val sv = UScroll(false); val back = CircleBtn("chevron.left") { goBack() }
  val t1 = Disp("", 64.0, cInk(), LEFT); val t2 = Disp("", 64.0, cInk(), LEFT); val sub = Cap("L'Art de la Vie · saved on this device", 9.5, cMute(), LEFT)
  val err = Plain("", FONT_SEMI, 13.0, cRed()); val fields = listOf(UField("Name"), UField("Email"), UField("Password (6+ characters)"))
  val go: UBtn = Btn("", cRed(), WHITE, 12.0) { submit() }; val swap = UV(); val swapL = ULabel(); val forgot = UV(); val forgotL = ULabel(); val eye = IconBtn("eye.slash", 16.0, cMute()) { eyeTap() }
  var busy = false; var pwHidden = true
  override fun scrollAtTop() = sv.offY <= 1
  init {
    add(sv); add(back)
    sv.add(t1); sv.add(t2); sv.add(sub)
    for ((i, f) in fields.withIndex()) {
      f.et.inputType = when (i) { 0 -> InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_WORDS or InputType.TYPE_TEXT_VARIATION_PERSON_NAME; 1 -> InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS; else -> InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD }
      if (i == 2) f.et.typeface = FONT_SEMI
      f.et.imeOptions = if (i == 2) EditorInfo.IME_ACTION_GO else EditorInfo.IME_ACTION_NEXT
      f.et.setOnEditorActionListener { _, _, _ -> if (i == 0) fields[1].et.requestFocus() else if (i == 1) fields[2].et.requestFocus() else submit(); true }
      sv.add(f)
    }
    fields[2].add(eye)
    err.lines = 2; sv.add(err)
    go.corner = 28.0; sv.add(go)
    swapL.face = FONT_HEAVY; swapL.size = 12.0; swapL.color = cRed(); swapL.align = CENTER; swapL.touchable = false; swap.add(swapL); swap.onTap = { toggle() }; sv.add(swap)
    forgotL.face = FONT_HEAVY; forgotL.size = 12.0; forgotL.color = cMute(); forgotL.text = "Forgot password?"; forgotL.align = CENTER; forgotL.touchable = false; forgot.add(forgotL); forgot.onTap = { forgotTap() }; sv.add(forgot)
    mode()
  }
  fun goBack() { HideKeyboard(this); ROOT?.dismiss(this, true) }
  fun eyeTap() {
    pwHidden = !pwHidden; val e = fields[2].et; val sel = e.selectionEnd
    e.inputType = InputType.TYPE_CLASS_TEXT or (if (pwHidden) InputType.TYPE_TEXT_VARIATION_PASSWORD else InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD)
    e.typeface = FONT_SEMI; e.setSelection(max(0, sel)); eye.setIcon(if (pwHidden) "eye.slash" else "eye", 16.0, cMute()); Hap(1)
  }
  fun toggle() { signup = !signup; err.text = ""; Hap(1); anim(0.25) { mode(); setNeedsLayout(); layoutIfNeeded() } }
  fun mode() {
    t1.text = if (signup) "CREATE" else "WELCOME"; t2.text = if (signup) "ACCOUNT" else "BACK"; fields[0].al = if (signup) 1.0 else 0.0; fields[0].touchable = signup
    RetitleBtn(go, if (signup) "Create account" else "Sign in", 12.0, WHITE)
    swapL.text = if (signup) "Have an account? Sign in" else "New here? Create an account"
    forgot.hidden = signup
  }
  override fun layoutSubviews() {
    val w = bounds.w; val T = ROOT?.safeT ?: 24.0
    back.frame = F(16, T + 6, 44, 44); sv.frame = F(0, T + 12, w, bounds.h - T - 12 - keyboard)
    var y = 0.0; t1.frame = F(20, y, w - 40, 60); y += 58; t2.frame = F(20, y, w - 40, 60); y += 70; sub.frame = F(20, y, w - 40, 16); y += 34
    fields[0].frame = F(20, y, w - 40, 52); if (signup) y += 62
    fields[1].frame = F(20, y, w - 40, 52); y += 62; fields[2].frame = F(20, y, w - 40, 52); y += 62
    eye.frame = F(w - 40 - 44, 4, 44, 44)
    if (!signup) { forgot.frame = F(20, y, w - 40, 22); forgotL.frame = F(0, 0, w - 40, 22); y += 26 }
    err.frame = F(20, y, w - 40, 34); y += 38; go.frame = F(20, y, w - 40, 56); y += 64; swap.frame = F(20, y, w - 40, 40); swapL.frame = F(0, 0, w - 40, 40); y += 48
    sv.contentH = y + 20
  }
  fun fail(m: String) { err.color = cRed(); err.text = m; Hap(2); busy = false; go.al = 1.0; RetitleBtn(go, if (signup) "Create account" else "Sign in", 12.0, WHITE) }
  fun forgotTap() {
    val email = fields[1].text.trim().lowercase()
    if (!email.contains("@") || !email.contains(".")) { fail("Enter your email above first."); return }
    err.color = cMute(); err.text = "Sending reset link…"; Hap(1)
    FBSendPasswordReset(email) { e -> if (e != null) fail(e) else { err.color = cInk(); err.text = "Check your email for a reset link."; Hap(2) } }
  }
  fun submit() {
    if (busy) return
    val name = fields[0].text.trim(); val email = fields[1].text.trim().lowercase(); val pw = fields[2].text
    if (signup && name.isEmpty()) { fail("Add your name."); return }
    if (!email.contains("@") || !email.contains(".")) { fail("Enter a valid email."); return }
    if (pw.length < 6) { fail("Password needs 6+ characters."); return }
    err.text = ""; busy = true; go.al = 0.5; RetitleBtn(go, "Please wait…", 12.0, WHITE); val up = signup
    val handle: (JMap?, String?) -> Unit = { json, e ->
      if (e != null) fail(e) else if (json != null) {
        val (idT, uid) = StoreAuth(json)
        val finish: (String?) -> Unit = { finalName -> gUser = mapOf("name" to (finalName ?: ""), "email" to email, "uid" to uid); Changed(); Hap(2); HideKeyboard(this); ROOT?.dismiss(this, true) }
        if (up && name.isNotEmpty()) { FBSetDisplayName(idT, name); FBSendVerifyEmail(idT); finish(name) } else FBLookupName(idT) { finish(it) }
      }
    }
    if (signup) FBSignUp(email, pw, handle) else FBSignIn(email, pw, handle)
  }
}
fun OpenAuth(signup: Boolean) { ROOT?.present(AuthView(signup)) }

// ---------- profile / settings (lives inside the settings card) ----------
class ProfileView : UV() {
  val avatar = UV(); val avDot = UV(); val panel = UV(); var avL = Disp("L", 34.0, cBG(), CENTER); val name = Disp("You", 54.0, cInk(), LEFT); val email = Cap("", 9.5, cMute(), LEFT); val foot = Cap("LONDiA USA · Version 5.0 · © 2026", 9.0, cMute(), CENTER)
  val rows = ArrayList<UV>(); val themeB = ArrayList<UBtn>(); val sizeB = ArrayList<UBtn>(); val iconB = ArrayList<UBtn>(); val footCells = ArrayList<UBtn>()
  val iconImgs = ArrayList<UImg>(); val sizeImgs = ArrayList<UImg>()
  var taps = 0; var confirmSO = false; val soLabel = Plain("Are you sure you want to sign out?", FONT_SEMI, 16.0, cInk(), CENTER); val soX = IconBtn("xmark", 20.0, cInk(), null); val soCheck = IconBtn("checkmark", 20.0, cRed(), null)
  val iconDefs = listOf(Triple("", "icon-192.png", "Dark"), Triple("White", "icon-white-192.png", "White"))
  init {
    if (gIcon != "" && gIcon != "White") { gIcon = ""; gSeason = ""; SaveState() }
    avatar.bg = cInk(); avatar.corner = 32.0; add(avatar); avatar.add(avL); avDot.bg = cRed(); avDot.corner = 4.5; avatar.add(avDot)
    name.fit = true; name.minScale = 0.5; add(name); add(email); add(panel)
    val ft = UV(); panel.add(ft); rows.add(ft)
    for (i in 0 until 2) { val c = UBtn(); c.pressStyle = 1; c.corner = 16.0; c.onTap = { footTap(i) }; ft.add(c); footCells.add(c) }
    val r0 = UV(); panel.add(r0); rows.add(r0)
    for (m in listOf("alerts", "auto", "light", "dark")) { val b = UBtn(); b.pressStyle = 2; b.ident = m; b.corner = 16.0; b.onTap = { if (m == "alerts") alertTap() else themeTap(m) }; r0.add(b); themeB.add(b) }
    val r1 = UV(); panel.add(r1); rows.add(r1)
    for (m in listOf("S", "M", "L", "XL")) { val b = UBtn(); b.pressStyle = 2; b.ident = m; b.corner = 16.0; b.onTap = { sizeTap(m) }; val iv = UImg(SilImg(1)); iv.touchable = false; b.add(iv); sizeImgs.add(iv); r1.add(b); sizeB.add(b) }
    val ic = UV(); panel.add(ic); rows.add(ic)
    for (d in iconDefs) { val b = UBtn(); b.pressStyle = 2; b.ident = d.first; b.clips = false; val iv = UImg(BundleImg(d.second)); iv.fill = true; iv.clips = true; iv.corner = 14.0; iv.touchable = false; b.add(iv); iconImgs.add(iv); b.onTap = { iconTap(d.first) }; ic.add(b); iconB.add(b) }
    soLabel.lines = 0; soLabel.al = 0.0; panel.add(soLabel)
    soX.al = 0.0; soX.touchable = false; soX.onTap = { Hap(1); setSO(false) }; panel.add(soX)
    soCheck.al = 0.0; soCheck.touchable = false; soCheck.onTap = { Hap(2); setSO(false); SignOut() }; panel.add(soCheck)
    foot.onTap = { footerTap() }; foot.touchable = true; add(foot)
    refreshValues()
    Bus.on(this, kChange) { refreshValues() }
  }
  override fun onDetachedFromWindow() { super.onDetachedFromWindow(); Bus.off(this) }
  override fun onAttachedToWindow() { super.onAttachedToWindow(); Bus.off(this); Bus.on(this, kChange) { refreshValues() } }
  fun footTap(i: Int) { if (i == 0) { Toast("Orders are coming soon"); return }; if (gUser != null) { Hap(1); setSO(true) } else OpenAuth(true) }
  fun setSO(on: Boolean) {
    confirmSO = on
    spring(0.4, 0.92) {
      for (b in themeB + sizeB + iconB) { b.al = if (on) 0.0 else 1.0; b.touchable = !on }
      soLabel.al = if (on) 1.0 else 0.0; soX.al = if (on) 1.0 else 0.0; soX.touchable = on; soCheck.al = if (on) 1.0 else 0.0; soCheck.touchable = on
    }
  }
  private val resetTaps = Runnable { taps = 0 }
  fun footerTap() {
    taps++; MAIN.removeCallbacks(resetTaps); MAIN.postDelayed(resetTaps, 2000)
    if (taps >= 5) { taps = 0; NoteSchedule("test", "LONDiA test", "Notifications work. Lock your phone to see it.", 10.0); Hap(2); Toast("Test sent · lock your phone") }
  }
  fun alertTap() { gAlerts = !gAlerts; ScheduleAll(); Hap(1); Changed() }
  fun themeTap(m: String) { if (m == gTheme) return; gTheme = m; Hap(1); SaveState(); ResolveDark(); Bus.post("LDTheme") }
  fun sizeTap(m: String) { gSize = m; Hap(1); Changed() }
  fun iconTap(n: String) {
    if (n == gIcon) return; gIcon = n; Hap(2); gSeason = ""
    val pm = APP.packageManager; val pkg = APP.packageName
    pm.setComponentEnabledSetting(ComponentName(pkg, "$pkg.IconWhite"), if (n == "White") PackageManager.COMPONENT_ENABLED_STATE_ENABLED else PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP)
    pm.setComponentEnabledSetting(ComponentName(pkg, "$pkg.IconDark"), if (n == "White") PackageManager.COMPONENT_ENABLED_STATE_DISABLED else PackageManager.COMPONENT_ENABLED_STATE_ENABLED, PackageManager.DONT_KILL_APP)
    SaveState(); refreshValues()
  }
  fun styleTile(b: UBtn, sym: String, on: Boolean) {
    val al = b.ident == "alerts"; val fg = if (on) (if (al) cRed() else cInk()) else Alpha(cInk(), 0.25)
    val k = sizeB.indexOf(b)
    if (k >= 0) { sizeImgs[k].tint = fg; return }
    if (footCells.contains(b)) { b.setIcon(sym, min(b.bounds.w, b.bounds.h) * 0.86, cInk()); return }
    b.setIcon(sym, min(b.bounds.w, b.bounds.h) * 0.58, fg)
  }
  fun refreshValues() {
    val u = gUser; val nm = u?.get("name") ?: ""; val first = if (u != null && nm.isNotEmpty()) nm.split(" ").first() else "You"
    name.text = first.uppercase(); SetCap(email, u?.get("email") ?: "Guest · L'Art de la Vie", 9.5, cMute())
    val src = if (nm.isEmpty()) (u?.get("email") ?: "") else nm; avL.text = if (u != null && src.isNotEmpty()) src.take(1).uppercase() else "L"
    val ts = listOf("circle.lefthalf.filled", "sun.max.fill", "moon.fill")
    for ((k, b) in themeB.withIndex()) if (k == 0) styleTile(b, if (gAlerts) "bell.fill" else "bell.slash.fill", gAlerts) else styleTile(b, ts[k - 1], b.ident == gTheme)
    for (b in sizeB) styleTile(b, "sil:1", b.ident == gSize)
    for ((k, b) in iconB.withIndex()) { val on = b.ident == gIcon; val iv = iconImgs[k]; iv.border = if (on) 3.0 else 0.0; iv.borderColor = cRed(); iv.al = if (on) 1.0 else 0.3 }
    if (footCells.size == 2) { styleTile(footCells[0], "shippingbox.fill", false); styleTile(footCells[1], if (u != null) "rectangle.portrait.and.arrow.right" else "person.crop.circle.fill", false) }
  }
  override fun layoutSubviews() {
    val w = bounds.w; val h = bounds.h; val T = 0.0; val B = 0.0; val small = h < 560
    val hy = T + (if (small) 12 else 18); val av = if (small) 50.0 else 64.0
    avatar.frame = F(20, hy, av, av); avatar.corner = av / 2; avL.frame = F(0, 0, av, av); avL.size = av * 0.53; avDot.frame = F(av * 0.62, av * 0.62, 9, 9)
    name.size = if (small) 44.0 else 54.0; name.frame = F(20 + av + 14, hy + 2, w - 40 - av - 14, if (small) 40 else 50); email.frame = F(20 + av + 14, hy + (if (small) 42 else 54), w - 40 - av - 14, 16)
    val py = hy + av + 14; val footH = 26.0; val ph = h - py - B - footH - 18; panel.frame = F(20, py, w - 40, ph); foot.frame = F(0, h - B - footH - 6, w, 16)
    val pw = w - 40; val rh0 = ph / 4; val pd = 4.0
    for ((k, r) in rows.withIndex()) r.frame = F(0, k * rh0, pw, rh0)
    val tw = pw / 4
    for ((k, b) in themeB.withIndex()) b.frame = F(k * tw, pd, tw, rh0 - 2 * pd)
    for ((k, b) in sizeB.withIndex()) { b.frame = F(k * tw, pd, tw, rh0 - 2 * pd); val bw = tw; val bh = rh0 - 2 * pd; val sc = 0.35 + 0.1933 * k; sizeImgs[k].frame = F(bw * (1 - sc) / 2, bh * (1 - sc) / 2, bw * sc, bh * sc) }
    val nI = iconB.size.toDouble(); val gw = pw / nI; val isz = mn(gw - 2 * pd, rh0 - 2 * pd)
    for ((k, b) in iconB.withIndex()) { b.frame = F(k * gw + (gw - isz) / 2, pd + (rh0 - 2 * pd - isz) / 2, isz, isz); iconImgs[k].frame = F(0, 0, isz, isz); iconImgs[k].corner = isz * 0.22 }
    val fw = pw / 2; for ((q, c) in footCells.withIndex()) c.frame = F(q * fw, pd, fw, rh0 - 2 * pd)
    soLabel.frame = F(16, rh0 + 8, pw - 32, rh0 - 16)
    soX.frame = F(0, 2 * rh0, pw / 2, 2 * rh0); soCheck.frame = F(pw / 2, 2 * rh0, pw / 2, 2 * rh0)
    val sz = mn(pw / 2, 2 * rh0) * 0.6; soX.setIcon("xmark", sz, cInk()); soCheck.setIcon("checkmark", sz, cRed())
    post { refreshValues() }
  }
}
