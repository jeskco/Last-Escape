// ===== LONDiA core (Android port): backend, data, state, theme, helpers =====
package com.londia.app

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Typeface
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.util.LruCache
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.text.SimpleDateFormat
import java.util.*
import java.util.concurrent.Executors

// ---------- event bus (NotificationCenter) ----------
object Bus {
  private val subs = ArrayList<Triple<Any, String, (Any?) -> Unit>>()
  fun on(owner: Any, name: String, f: (Any?) -> Unit) { subs.add(Triple(owner, name, f)) }
  fun off(owner: Any) { subs.removeAll { it.first === owner } }
  fun post(name: String, obj: Any? = null) { for (s in subs.filter { it.second == name }) s.third(obj) }
}
const val kChange = "LDChanged"
const val kRebuild = "LDRebuild"
const val kOpenSettings = "LDOpenSettings"
const val kCloseSettings = "LDCloseSettings"
const val kOpenItem = "LDOpenItem"
const val kGoTab = "LDGoTab"

var gSeason = ""
var gBrandName = "LONDiA"
var gAccent = "red"

// ---------- backend ----------
const val FB_API_KEY = "AIzaSyBNRfBZ8dQlBOnxDJ3IAAPADKh7Z7qsLSE"
const val FB_PROJECT = "londia-app"
const val FS_BASE = "https://firestore.googleapis.com/v1/projects/$FB_PROJECT/databases/(default)/documents"
typealias JMap = Map<String, Any?>
private val NET = Executors.newFixedThreadPool(4)

fun jsonToMap(o: JSONObject): Map<String, Any?> { val m = HashMap<String, Any?>(); for (k in o.keys()) m[k] = jsonVal(o.opt(k)); return m }
fun jsonVal(v: Any?): Any? = when (v) { is JSONObject -> jsonToMap(v); is JSONArray -> (0 until v.length()).map { jsonVal(v.opt(it)) }; JSONObject.NULL -> null; else -> v }
fun mapToJson(m: Map<String, Any?>): JSONObject { val o = JSONObject(); for ((k, v) in m) o.put(k, when (v) { is Map<*, *> -> @Suppress("UNCHECKED_CAST") mapToJson(v as Map<String, Any?>); else -> v }); return o }

/// low-level request; callback runs on the main thread with (status, parsed json)
fun Http(method: String, url: String, body: String?, contentType: String = "application/json", bearer: String? = null, cb: (Int, JMap?) -> Unit) {
  NET.execute {
    var code = 0; var json: JMap? = null
    try {
      val c = URL(url).openConnection() as HttpURLConnection
      c.requestMethod = if (method == "PATCH") "POST" else method
      if (method == "PATCH") c.setRequestProperty("X-HTTP-Method-Override", "PATCH")
      c.connectTimeout = 15000; c.readTimeout = 20000
      if (bearer != null && bearer.isNotEmpty()) c.setRequestProperty("Authorization", "Bearer $bearer")
      if (body != null) { c.doOutput = true; c.setRequestProperty("Content-Type", contentType); c.outputStream.use { it.write(body.toByteArray()) } }
      code = c.responseCode
      val txt = (if (code in 200..299) c.inputStream else c.errorStream)?.bufferedReader()?.use { it.readText() } ?: ""
      if (txt.isNotEmpty()) json = try { jsonToMap(JSONObject(txt)) } catch (e: Exception) { null }
    } catch (e: Exception) { code = 0 }
    val cc = code; val jj = json
    onMain { cb(cc, jj) }
  }
}
fun HttpPostJSON(url: String, body: JMap, cb: (JMap?, Int, Boolean) -> Unit) = Http("POST", url, mapToJson(body).toString()) { code, j -> cb(j, code, code == 0) }

private val prefs: SharedPreferences by lazy { APP.getSharedPreferences("ld", Context.MODE_PRIVATE) }
private val keys: SharedPreferences by lazy { APP.getSharedPreferences("ld_keys", Context.MODE_PRIVATE) }
fun KSet(k: String, v: String?) { keys.edit().apply { if (v.isNullOrEmpty()) remove(k) else putString(k, v) }.apply() }
fun KGet(k: String): String? = keys.getString(k, null)
fun Token(): String = KGet("ld_idtoken") ?: ""

fun S(v: Any?): String? = when (v) { is String -> v; is Number -> v.toString(); else -> null }
fun I(v: Any?): Int? = when (v) { is Int -> v; is Long -> v.toInt(); is Double -> v.toInt(); is Number -> v.toInt(); is String -> v.toIntOrNull(); else -> null }
fun B(v: Any?): Boolean = when (v) { is Boolean -> v; is Number -> v.toInt() != 0; else -> false }

@Suppress("UNCHECKED_CAST")
fun FSVal(v: Any?): Any? {
  val m = v as? Map<String, Any?> ?: return null
  m["stringValue"]?.let { return S(it) }
  m["timestampValue"]?.let { return S(it) }
  m["integerValue"]?.let { return I(it) ?: 0 }
  m["doubleValue"]?.let { return (it as? Number)?.toDouble() }
  m["booleanValue"]?.let { return B(it) }
  return null
}
@Suppress("UNCHECKED_CAST")
fun FSFields(doc: JMap): HashMap<String, Any?> {
  val o = HashMap<String, Any?>(); val f = doc["fields"] as? Map<String, Any?> ?: return o
  for ((k, v) in f) { val x = FSVal(v); if (x != null) o[k] = x }
  return o
}
@Suppress("UNCHECKED_CAST")
fun FSList(collection: String, cb: (List<HashMap<String, Any?>>) -> Unit) {
  Http("GET", "$FS_BASE/$collection?key=$FB_API_KEY&pageSize=300", null) { _, j ->
    val out = ArrayList<HashMap<String, Any?>>()
    (j?.get("documents") as? List<Any?>)?.forEach { d ->
      val doc = d as? JMap ?: return@forEach; val f = FSFields(doc)
      S(doc["name"])?.split("/")?.lastOrNull()?.let { f["__id"] = it }; out.add(f)
    }
    cb(out)
  }
}
fun FSEncode(plain: JMap): JMap {
  val f = HashMap<String, Any?>()
  for ((k, v) in plain) when (v) {
    is String -> f[k] = mapOf("stringValue" to v)
    is Boolean -> f[k] = mapOf("booleanValue" to v)
    is Int -> f[k] = mapOf("integerValue" to v.toString())
  }
  return mapOf("fields" to f)
}
fun FBRefreshToken(cb: (Boolean) -> Unit) {
  val ref = KGet("ld_reftoken"); if (ref.isNullOrEmpty()) { onMain { cb(false) }; return }
  Http("POST", "https://securetoken.googleapis.com/v1/token?key=$FB_API_KEY", "grant_type=refresh_token&refresh_token=" + URLEncoder.encode(ref, "UTF-8"), "application/x-www-form-urlencoded") { _, j ->
    val nid = S(j?.get("id_token")) ?: ""; val nref = S(j?.get("refresh_token")) ?: ""; val uid = S(j?.get("user_id")) ?: ""
    if (nid.isNotEmpty()) { KSet("ld_idtoken", nid); if (nref.isNotEmpty()) KSet("ld_reftoken", nref); if (uid.isNotEmpty()) KSet("ld_uid", uid); cb(true) } else cb(false)
  }
}
private fun FSAuthReq(method: String, collection: String, id: String, body: JMap?, tok: String, cb: (Int) -> Unit) {
  val url = "$FS_BASE/$collection/" + URLEncoder.encode(id, "UTF-8").replace("+", "%20") + "?key=$FB_API_KEY"
  Http(method, url, body?.let { mapToJson(FSEncode(it)).toString() }, bearer = tok) { code, _ -> cb(code) }
}
private fun FSWithRetry(method: String, collection: String, id: String, body: JMap?, tok: String, cb: ((Boolean) -> Unit)?) {
  FSAuthReq(method, collection, id, body, tok) { code ->
    if (code in 200..299) { cb?.invoke(true); return@FSAuthReq }
    if (code == 401 || code == 403) { FBRefreshToken { ok -> if (!ok) cb?.invoke(false) else FSAuthReq(method, collection, id, body, Token()) { c2 -> cb?.invoke(c2 in 200..299) } }; return@FSAuthReq }
    cb?.invoke(false)
  }
}
fun FSUpsertAuth(collection: String, id: String, plain: JMap, tok: String, cb: ((Boolean) -> Unit)?) = FSWithRetry("PATCH", collection, id, plain, tok, cb)
fun FSDeleteAuth(collection: String, id: String, tok: String, cb: ((Boolean) -> Unit)?) = FSWithRetry("DELETE", collection, id, null, tok, cb)

private fun isoOut(): SimpleDateFormat = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }
fun ISOFromDate(d: Date): String = isoOut().format(d)
fun DateFromISO(s: String?): Date {
  if (s.isNullOrEmpty()) return Date()
  for (p in listOf("yyyy-MM-dd'T'HH:mm:ss'Z'", "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", "yyyy-MM-dd'T'HH:mm:ssXXX", "yyyy-MM-dd'T'HH:mm:ss.SSSXXX")) {
    try { val f = SimpleDateFormat(p, Locale.US); f.timeZone = TimeZone.getTimeZone("UTC"); return f.parse(s.replace(Regex("(\\.\\d{3})\\d+"), "$1")) ?: continue } catch (e: Exception) {}
  }
  return Date()
}
@Suppress("UNCHECKED_CAST")
fun FBErrMsg(json: JMap?, failed: Boolean): String {
  if (failed) return "Couldn't connect. Check your internet and try again."
  val code = S((json?.get("error") as? JMap)?.get("message")) ?: ""
  return when {
    code.startsWith("EMAIL_EXISTS") -> "That email already has an account."
    code.startsWith("EMAIL_NOT_FOUND") || code.startsWith("INVALID_PASSWORD") || code.startsWith("INVALID_LOGIN_CREDENTIALS") -> "Wrong email or password."
    code.startsWith("WEAK_PASSWORD") -> "Password needs 6+ characters."
    code.startsWith("TOO_MANY_ATTEMPTS_TRY_LATER") -> "Too many tries. Wait a bit and try again."
    code.startsWith("INVALID_EMAIL") -> "Enter a valid email."
    else -> "Something went wrong. Try again."
  }
}
private const val ID_BASE = "https://identitytoolkit.googleapis.com/v1/accounts"
fun FBSignUp(email: String, pw: String, cb: (JMap?, String?) -> Unit) = HttpPostJSON("$ID_BASE:signUp?key=$FB_API_KEY", mapOf("email" to email, "password" to pw, "returnSecureToken" to true)) { j, st, f -> if (st != 200) cb(null, FBErrMsg(j, f)) else cb(j, null) }
fun FBSignIn(email: String, pw: String, cb: (JMap?, String?) -> Unit) = HttpPostJSON("$ID_BASE:signInWithPassword?key=$FB_API_KEY", mapOf("email" to email, "password" to pw, "returnSecureToken" to true)) { j, st, f -> if (st != 200) cb(null, FBErrMsg(j, f)) else cb(j, null) }
fun FBSetDisplayName(tok: String, name: String) = HttpPostJSON("$ID_BASE:update?key=$FB_API_KEY", mapOf("idToken" to tok, "displayName" to name, "returnSecureToken" to false)) { _, _, _ -> }
@Suppress("UNCHECKED_CAST")
fun FBLookupName(tok: String, cb: (String?) -> Unit) = HttpPostJSON("$ID_BASE:lookup?key=$FB_API_KEY", mapOf("idToken" to tok)) { j, st, _ ->
  if (st != 200) cb(null) else cb(S(((j?.get("users") as? List<Any?>)?.firstOrNull() as? JMap)?.get("displayName")))
}
fun FBSendPasswordReset(email: String, cb: (String?) -> Unit) = HttpPostJSON("$ID_BASE:sendOobCode?key=$FB_API_KEY", mapOf("requestType" to "PASSWORD_RESET", "email" to email)) { j, st, f -> cb(if (st != 200) FBErrMsg(j, f) else null) }
fun FBSendVerifyEmail(tok: String) = HttpPostJSON("$ID_BASE:sendOobCode?key=$FB_API_KEY", mapOf("requestType" to "VERIFY_EMAIL", "idToken" to tok)) { _, _, _ -> }
fun StoreAuth(j: JMap): Pair<String, String> {
  val idT = S(j["idToken"]) ?: ""; val refT = S(j["refreshToken"]) ?: ""; val uid = S(j["localId"]) ?: ""
  KSet("ld_idtoken", idT); KSet("ld_reftoken", refT); KSet("ld_uid", uid); return Pair(idT, uid)
}
fun SignOut() { gUser = null; KSet("ld_idtoken", null); KSet("ld_reftoken", null); KSet("ld_uid", null); Changed() }

// ---------- colors + fonts ----------
var isDark = false
fun ResolveDark() {
  isDark = when (gTheme) { "dark" -> true; "light" -> false; else -> (APP.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES }
}
fun Dyn(l: Int, d: Int) = if (isDark) d else l
fun Hex(h: Long): Int = (0xFF000000 or (h and 0xFFFFFF)).toInt()
fun Alpha(c: Int, a: Double): Int = Color.argb((Color.alpha(c) * a).toInt().coerceIn(0, 255), Color.red(c), Color.green(c), Color.blue(c))
fun White(w: Double, a: Double = 1.0): Int { val v = (w * 255).toInt(); return Color.argb((a * 255).toInt(), v, v, v) }
val AccentThemes = mapOf("red" to 0xE10600L, "blue" to 0x1C56D6L, "green" to 0x149A4BL, "purple" to 0x7A3FE0L, "orange" to 0xE2650CL, "black" to 0x141414L)
fun AccentColor() = Hex(AccentThemes[gAccent] ?: 0xE10600L)
fun cBG() = when (gSeason) { "halloween" -> Dyn(Hex(0xF4EFE8), Hex(0x171310)); "thanksgiving" -> Dyn(Hex(0xF4EDE0), Hex(0x191410)); "christmas" -> Dyn(Hex(0xEEF2EC), Hex(0x101713)); else -> Dyn(Hex(0xF1F0EC), Hex(0x161615)) }
fun cInk() = Dyn(Hex(0x0B0B0A), Hex(0xF2F1ED))
fun cMute() = Dyn(Hex(0x8E8D88), Hex(0x8A8985))
fun cSoft() = Dyn(White(0.0, 0.07), White(1.0, 0.09))
fun cLine() = Dyn(White(0.0, 0.13), White(1.0, 0.15))
fun cPanel() = Dyn(Hex(0xD0CFCA), Hex(0x2E2E2D))
// the iOS panels are a thin blur + 70% tint; without a backdrop blur a slightly stronger tint reads the same
fun cTint() = Dyn(Alpha(Hex(0xEDECE8), 0.82), Alpha(Hex(0x0A0A0A), 0.55))
fun cRed() = when (gSeason) { "halloween" -> Hex(0xF26A00); "thanksgiving" -> Hex(0xB4531A); "christmas" -> Hex(0x178A4E); else -> AccentColor() }
val WHITE = Color.WHITE
val BLACK = Color.BLACK
val CLEAR = Color.TRANSPARENT

val FONT_DISP: Typeface by lazy { try { Typeface.createFromAsset(APP.assets, "fonts/display.ttf") } catch (e: Exception) { Typeface.create("sans-serif-condensed", Typeface.BOLD) } }
val FONT_SYM: Typeface by lazy { Typeface.createFromAsset(APP.assets, "fonts/sym.ttf") }
val FONT_HEAVY: Typeface by lazy { Typeface.create(Typeface.DEFAULT, 900, false) }
val FONT_SEMI: Typeface by lazy { Typeface.create(Typeface.DEFAULT, 600, false) }
val FONT_MED: Typeface by lazy { Typeface.create(Typeface.DEFAULT, 500, false) }

// SF Symbol name -> (Material Symbols codepoint, filled)
val SYMS = mapOf(
  "heart" to (0xe87d to false), "heart.fill" to (0xe87d to true), "house" to (0xe88a to false), "house.fill" to (0xe88a to true),
  "text.alignleft" to (0xe236 to false), "drop" to (0xe798 to false), "drop.fill" to (0xe798 to true), "bag" to (0xf1cc to false), "bag.fill" to (0xf1cc to true),
  "bell" to (0xe7f4 to false), "bell.fill" to (0xe7f4 to true), "bell.slash.fill" to (0xe7f6 to true), "chevron.left" to (0xe408 to false),
  "pencil" to (0xe150 to false), "trash" to (0xe872 to false), "plus" to (0xe145 to false), "checkmark" to (0xe5ca to false), "xmark" to (0xe14c to false),
  "circle.lefthalf.filled" to (0xeb37 to true), "sun.max.fill" to (0xe518 to true), "moon.fill" to (0xe51c to true), "shippingbox.fill" to (0xf569 to true),
  "person.crop.circle.fill" to (0xe853 to true), "rectangle.portrait.and.arrow.right" to (0xe9ba to false), "eye" to (0xe417 to false), "eye.slash" to (0xe8f5 to false))
/// an SF-Symbol-like icon label; `pt` is the iOS symbol point size
fun Sym(name: String, pt: Double, color: Int): ULabel {
  val l = ULabel(); SetSym(l, name, pt, color); l.align = CENTER; l.touchable = false; return l
}
fun SetSym(l: ULabel, name: String, pt: Double, color: Int) {
  val s = SYMS[name] ?: (0xe5ca to false)
  l.face = FONT_SYM; l.size = pt * 1.32; l.color = color; l.kern = 0.0
  l.variation = "'FILL' ${if (s.second) 1 else 0}, 'wght' 600, 'opsz' 24"; l.text = String(Character.toChars(s.first))
}

// UILabel factories (Cap = spaced uppercase heavy caption, Disp = condensed display)
fun Cap(t: String, sz: Double, c: Int, a: Int): ULabel { val l = ULabel(); SetCap(l, t, sz, c); l.align = a; l.touchable = false; return l }
fun SetCap(l: ULabel, t: String, sz: Double, c: Int) { l.text = t.uppercase(); l.face = FONT_HEAVY; l.size = sz; l.color = c; l.kern = 0.16 }
fun Disp(t: String, sz: Double, c: Int, a: Int): ULabel { val l = ULabel(); l.text = t.uppercase(); l.face = FONT_DISP; l.size = sz; l.color = c; l.align = a; l.touchable = false; return l }
fun Plain(t: String, face: Typeface, sz: Double, c: Int, a: Int = LEFT): ULabel { val l = ULabel(); l.text = t; l.face = face; l.size = sz; l.color = c; l.align = a; l.touchable = false; return l }
fun Line(): UV { val v = UV(); v.bg = cLine(); return v }
fun Hap(s: Int) {
  try {
    val v = APP.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator ?: return
    if (Build.VERSION.SDK_INT >= 29) v.vibrate(VibrationEffect.createPredefined(if (s >= 2) VibrationEffect.EFFECT_CLICK else VibrationEffect.EFFECT_TICK))
    else v.vibrate(VibrationEffect.createOneShot(if (s >= 2) 18 else 8, VibrationEffect.DEFAULT_AMPLITUDE))
  } catch (e: Exception) {}
}

// press button (PButton): background, uppercase caption title, optional icon
open class UBtn : UV() {
  val title = ULabel().also { it.align = CENTER; it.touchable = false }
  var icon: ULabel? = null
  init { add(title); pressStyle = 1; clips = true }
  override fun layoutSubviews() { title.frame = bounds; icon?.frame = bounds }
  fun setIcon(name: String, pt: Double, color: Int) { val i = icon ?: Sym(name, pt, color).also { icon = it; add(it) }; SetSym(i, name, pt, color); i.frame = bounds }
}
fun Btn(title: String, bg: Int, fg: Int, sz: Double, tap: (() -> Unit)?): UBtn { val b = UBtn(); b.bg = bg; RetitleBtn(b, title, sz, fg); b.onTap = tap; return b }
fun RetitleBtn(b: UBtn, t: String, sz: Double, fg: Int) = SetCap(b.title, t, sz, fg)
/// image-only button (heart, chevrons): dims while pressed like a UIButton
fun IconBtn(name: String, pt: Double, color: Int, tap: (() -> Unit)?): UBtn { val b = UBtn(); b.pressStyle = 2; b.clips = false; b.setIcon(name, pt, color); b.onTap = tap; return b }

// ---------- data ----------
const val kDemoShop = "demo"
class Item { var iid = ""; var cat = "Tees"; var name = ""; var code = ""; var color = ""; var drop = ""; var ownerId = kDemoShop; var desc: String? = null; var imgURL: String? = null; var price = 0 }
class Drop { var did = ""; var name = ""; var nick = ""; var ownerId = kDemoShop; var date = Date() }
class Shop { var shopId = ""; var name = ""; var accent = "red"; var logoURL: String? = null }
var gItems = ArrayList<Item>()
var gDrops = ArrayList<Drop>()
val gShops = HashMap<String, Shop>()
var gUser: Map<String, String>? = null

fun DateAt(y: Int, m: Int, d: Int, h: Int): Date { val c = Calendar.getInstance(); c.clear(); c.set(y, m - 1, d, h, 0, 0); return c.time }
fun LoadData() {
  gDrops = arrayListOf(
    Drop().apply { did = "d1"; name = "Drop 01 · The Tees"; nick = "The Tees"; date = DateAt(2026, 12, 15, 20) },
    Drop().apply { did = "d2"; name = "Drop 02 · The Hoodies"; nick = "The Hoodies"; date = DateAt(2027, 1, 15, 20) },
    Drop().apply { did = "d3"; name = "Drop 03 · The Pants"; nick = "The Pants"; date = DateAt(2027, 1, 15, 20) })
  gShops[kDemoShop] = Shop().apply { shopId = kDemoShop; name = gBrandName }
  val rows = listOf(
    listOf("SH-01", "tee-lift", "Elevator", "Tees", "45", "d1", ""), listOf("SH-02", "tee-fire", "Bonfire", "Tees", "45", "d1", ""),
    listOf("SH-03", "tee-cards", "Card Table", "Tees", "45", "d1", ""), listOf("SH-04", "tee-door", "Open Door", "Tees", "45", "d1", ""),
    listOf("SH-05", "tee-chair", "Lawn Chair", "Tees", "45", "d1", ""),
    listOf("HD-01", "hood-white", "Hoodie White", "Hoodies", "95", "d2", "white"), listOf("HD-02", "hood-black", "Hoodie Black", "Hoodies", "95", "d2", "black"),
    listOf("HD-03", "hood-grey", "Hoodie Grey", "Hoodies", "95", "d2", "grey"), listOf("HD-04", "hood-yellow", "Hoodie Yellow", "Hoodies", "95", "d2", "yellow"),
    listOf("HD-05", "hood-blue", "Hoodie Blue", "Hoodies", "95", "d2", "blue"),
    listOf("PT-01", "pant-white", "Pants White", "Pants", "85", "d3", "white"), listOf("PT-02", "pant-black", "Pants Black", "Pants", "85", "d3", "black"),
    listOf("PT-03", "pant-grey", "Pants Grey", "Pants", "85", "d3", "grey"), listOf("PT-04", "pant-yellow", "Pants Yellow", "Pants", "85", "d3", "yellow"),
    listOf("PT-05", "pant-blue", "Pants Blue", "Pants", "85", "d3", "blue"))
  gItems = ArrayList(rows.map { r -> Item().apply { code = r[0]; iid = r[1]; name = r[2]; cat = r[3]; price = r[4].toInt(); drop = r[5]; color = r[6] } })
}
fun ItemById(i: String?) = gItems.firstOrNull { it.iid == i }
fun DropById(i: String?) = gDrops.firstOrNull { it.did == i }
fun DropFor(it: Item): Drop = DropById(it.drop) ?: gDrops.firstOrNull() ?: Drop().apply { did = it.drop }
fun IsLive(it: Item) = DropFor(it).date.time <= System.currentTimeMillis()
fun NextDrop(): Drop? = gDrops.filter { it.date.time > System.currentTimeMillis() }.minByOrNull { it.date.time }
fun Fmt(f: String, d: Date): String = SimpleDateFormat(f, Locale.getDefault()).format(d)
fun DateShort(d: Date) = Fmt("MMM d", d)
fun Kind(it: Item) = if (it.cat == "Tees") "Tee" else if (it.cat == "Hoodies") "Hoodie" else "Pants"
fun SubLine(it: Item) = if (it.color.isEmpty()) Kind(it) else "${Kind(it)} · ${it.color.replaceFirstChar { c -> c.uppercase() }}"
fun DescFor(it: Item): String {
  it.desc?.let { if (it.isNotEmpty()) return it }
  if (it.cat == "Tees") return "Heavyweight tee with hand-drawn art from the L'Art de la Vie collection."
  if (it.cat == "Hoodies") return "Heavyweight fleece hoodie with the $gBrandName wordmark across the chest."
  return "Matching fleece pants with $gBrandName on the leg. Pairs with the hoodie."
}
fun Money(p: Int) = "$$p"
fun Pad(n: Int) = if (n < 10) "0$n" else "$n"

// ---------- images ----------
private val imgCache = object : LruCache<String, Bitmap>(48 * 1024 * 1024) { override fun sizeOf(k: String, v: Bitmap) = v.byteCount }
fun ImgOverrideDir(kind: String): File { val d = File(APP.cacheDir, "ld_img/$kind"); d.mkdirs(); return d }
fun Img(iid: String, kind: String): Bitmap? {
  val k = "$kind/$iid"; imgCache.get(k)?.let { return it }
  val of = File(ImgOverrideDir(kind), "$iid.png")
  var b: Bitmap? = if (of.exists()) BitmapFactory.decodeFile(of.path) else null
  if (b == null) for (p in listOf("img/$kind/$iid.webp", "$kind/$iid.webp")) { b = try { APP.assets.open(p).use { BitmapFactory.decodeStream(it) } } catch (e: Exception) { null }; if (b != null) break }
  if (b != null) imgCache.put(k, b)
  return b
}
private val trimCache = WeakHashMap<Bitmap, Bitmap>()
/// crops transparent margins off a product cut-out so it fills its frame
fun TrimImg(im: Bitmap?): Bitmap? {
  if (im == null || im.width < 2 || im.height < 2) return im
  trimCache[im]?.let { return it }
  val sw = 160; val sh = maxOf(1, im.height * sw / im.width)
  val small = Bitmap.createScaledBitmap(im, sw, sh, true); val px = IntArray(sw * sh); small.getPixels(px, 0, sw, 0, 0, sw, sh)
  var x0 = sw; var y0 = sh; var x1 = 0; var y1 = 0
  for (y in 0 until sh) for (x in 0 until sw) if ((px[y * sw + x] ushr 24) > 12) { if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y }
  if (x1 <= x0 || y1 <= y0) return im
  val fx = im.width.toDouble() / sw; val fy = im.height.toDouble() / sh
  val rx = maxOf(0, ((x0 - 1) * fx).toInt()); val ry = maxOf(0, ((y0 - 1) * fy).toInt())
  val rw = minOf(im.width - rx, ((x1 - x0 + 3) * fx).toInt()); val rh = minOf(im.height - ry, ((y1 - y0 + 3) * fy).toInt())
  if (rw <= 0 || rh <= 0) return im
  val out = Bitmap.createBitmap(im, rx, ry, rw, rh); trimCache[im] = out; return out
}
private val bundleCache = HashMap<String, Bitmap?>()
fun BundleImg(name: String): Bitmap? = bundleCache.getOrPut(name) { try { APP.assets.open(name).use { BitmapFactory.decodeStream(it) } } catch (e: Exception) { null } }

// ---------- state ----------
class BagLine(val id: String, val size: String, var q: Int)
var gSaved = ArrayList<String>()
var gBag = ArrayList<BagLine>()
var gSize = "M"; var gTheme = "auto"; var gIcon = ""
var gRemind = HashMap<String, Boolean>()
var gAlerts = true
fun LoadState() {
  val p = prefs
  gSaved = ArrayList(try { JSONArray(p.getString("ld_saved", "[]")).let { a -> (0 until a.length()).map { a.getString(it) } } } catch (e: Exception) { emptyList() })
  gBag = ArrayList(try { JSONArray(p.getString("ld_bag", "[]")).let { a -> (0 until a.length()).map { val o = a.getJSONObject(it); BagLine(o.getString("id"), o.optString("size", "M"), o.optInt("q", 1)) } } } catch (e: Exception) { emptyList() })
  gSize = p.getString("ld_size", "M") ?: "M"; gTheme = p.getString("ld_theme", "auto") ?: "auto"; gIcon = p.getString("ld_icon", "") ?: ""
  gRemind = HashMap(); try { val o = JSONObject(p.getString("ld_remind", "{}") ?: "{}"); for (k in o.keys()) gRemind[k] = o.optBoolean(k) } catch (e: Exception) {}
  gAlerts = p.getBoolean("ld_alerts", true)
  gUser = try { p.getString("ld_user", null)?.let { s -> val o = JSONObject(s); o.keys().asSequence().associateWith { o.optString(it) } } } catch (e: Exception) { null }
  gSeason = p.getString("ld_season", "") ?: ""; gBrandName = p.getString("ld_brand", "LONDiA") ?: "LONDiA"; gAccent = p.getString("ld_accent", "red") ?: "red"
}
fun SaveState() {
  prefs.edit().apply {
    putString("ld_saved", JSONArray(gSaved).toString())
    putString("ld_bag", JSONArray(gBag.map { JSONObject().put("id", it.id).put("size", it.size).put("q", it.q) }).toString())
    putString("ld_size", gSize); putString("ld_theme", gTheme); putString("ld_icon", gIcon); putString("ld_remind", JSONObject(gRemind as Map<*, *>).toString())
    putBoolean("ld_alerts", gAlerts); putString("ld_season", gSeason); putString("ld_brand", gBrandName); putString("ld_accent", gAccent)
    val u = gUser; if (u != null) putString("ld_user", JSONObject(u as Map<*, *>).toString()) else remove("ld_user")
  }.apply()
}
fun UDBool(k: String) = prefs.getBoolean(k, false)
fun UDSetBool(k: String, v: Boolean) = prefs.edit().putBoolean(k, v).apply()
fun UDDouble(k: String) = prefs.getLong(k, 0L) / 1000.0
fun Stamp() = prefs.edit().putLong("ld_last", System.currentTimeMillis()).apply()
fun NowSec() = System.currentTimeMillis() / 1000.0
fun Changed() { SaveState(); Bus.post(kChange) }

fun ClearItemImageOverride(it: Item) {
  val vk = "ld_imgv_" + it.iid; if (prefs.getString(vk, null) == null) return
  for (kind in listOf("thumb", "med", "hires")) { File(ImgOverrideDir(kind), "${it.iid}.png").delete(); imgCache.remove("$kind/${it.iid}") }
  prefs.edit().remove(vk).apply()
}
fun StoreItemImageData(it: Item, png: ByteArray?) {
  if (png == null || it.iid.isEmpty()) return
  for (kind in listOf("thumb", "med", "hires")) { File(ImgOverrideDir(kind), "${it.iid}.png").writeBytes(png); imgCache.remove("$kind/${it.iid}") }
  it.imgURL?.let { u -> if (u.isNotEmpty()) prefs.edit().putString("ld_imgv_" + it.iid, u).apply() }
}
fun DownloadItemImage(it: Item) {
  val s = it.imgURL ?: return; if (s.isEmpty() || prefs.getString("ld_imgv_" + it.iid, null) == s) return
  NET.execute {
    try {
      val bytes = URL(s).openStream().use { st -> st.readBytes() }
      if (BitmapFactory.decodeByteArray(bytes, 0, bytes.size) != null) onMain { StoreItemImageData(it, bytes); Changed() }
    } catch (e: Exception) {}
  }
}
fun SyncCatalog() {
  FSList("shops") { sDocs ->
    for (f in sDocs) { val sid = S(f["__id"]) ?: continue; val s = gShops[sid] ?: Shop(); s.shopId = sid; s.name = S(f["name"]) ?: s.name; s.logoURL = S(f["logo"]); s.accent = S(f["accent"]) ?: "red"; gShops[sid] = s }
    FSList("catalog_drops") { dDocs ->
      if (dDocs.isNotEmpty()) {
        val nd = dDocs.mapNotNull { f -> val id = S(f["__id"]) ?: return@mapNotNull null; Drop().apply { did = id; name = S(f["name"]) ?: id; nick = S(f["nick"]) ?: name; date = DateFromISO(S(f["date"])); ownerId = S(f["ownerId"]) ?: kDemoShop } }
        if (nd.isNotEmpty()) gDrops = ArrayList(nd)
      }
      FSList("catalog_items") { iDocs ->
        if (iDocs.isNotEmpty()) {
          val merged = ArrayList(gItems); val live = HashSet<String>()
          for (f in iDocs) {
            val iid = S(f["__id"]) ?: continue
            if (B(f["hidden"])) { merged.removeAll { it.iid == iid }; continue }
            live.add(iid)
            val it = merged.firstOrNull { it.iid == iid } ?: Item().also { n -> n.iid = iid; merged.add(n) }
            it.code = S(f["code"]) ?: (if (it.code.isEmpty()) iid else it.code); it.cat = S(f["cat"]) ?: it.cat; it.color = S(f["color"]) ?: ""
            it.drop = S(f["drop"]) ?: (if (it.drop.isEmpty()) "d1" else it.drop); it.price = I(f["price"]) ?: it.price
            it.name = S(f["name"]) ?: it.code; it.desc = S(f["desc"]); it.imgURL = S(f["img"]); it.ownerId = S(f["ownerId"]) ?: kDemoShop
            if (it.imgURL.isNullOrEmpty()) ClearItemImageOverride(it)
          }
          merged.removeAll { !live.contains(it.iid) }
          gItems = merged; gItems.forEach { DownloadItemImage(it) }
        }
        Changed()
      }
    }
  }
}
fun Toast(t: String) { }
fun IsSaved(i: String) = gSaved.contains(i)
fun ToggleSaved(i: String) { if (IsSaved(i)) gSaved.remove(i) else gSaved.add(i); Hap(1); Changed() }
fun BagCount() = gBag.sumOf { it.q }
fun BagTotal() = gBag.sumOf { d -> (ItemById(d.id)?.price ?: 0) * d.q }
fun AddBag(i: String, sz: String) { val l = gBag.firstOrNull { it.id == i && it.size == sz }; if (l != null) l.q += 1 else gBag.add(BagLine(i, sz, 1)); Changed() }
fun BagQty(k: Int, delta: Int) { if (k < 0 || k >= gBag.size) return; val q = gBag[k].q + delta; if (q <= 0) gBag.removeAt(k) else gBag[k].q = q; Changed() }

// ---------- reminders (local notifications) ----------
const val CHANNEL = "drops"
class NoteReceiver : BroadcastReceiver() {
  override fun onReceive(c: Context, i: Intent) {
    val nm = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    if (Build.VERSION.SDK_INT >= 26) nm.createNotificationChannel(NotificationChannel(CHANNEL, "Drop reminders", NotificationManager.IMPORTANCE_HIGH))
    val open = PendingIntent.getActivity(c, 0, Intent(c, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
    val n = android.app.Notification.Builder(c, CHANNEL).setSmallIcon(R.drawable.ic_note).setContentTitle(i.getStringExtra("t")).setContentText(i.getStringExtra("b"))
      .setAutoCancel(true).setContentIntent(open).build()
    nm.notify(i.getStringExtra("id").hashCode(), n)
  }
}
private fun notePI(ident: String, t: String?, b: String?, flags: Int): PendingIntent? {
  val i = Intent(APP, NoteReceiver::class.java).putExtra("id", ident).putExtra("t", t).putExtra("b", b)
  return PendingIntent.getBroadcast(APP, ident.hashCode(), i, flags or PendingIntent.FLAG_IMMUTABLE)
}
var onNeedNotePermission: (() -> Unit)? = null
fun NoteSchedule(ident: String, title: String, body: String, dt: Double) {
  if (dt < 1) return
  onNeedNotePermission?.invoke()
  val am = APP.getSystemService(Context.ALARM_SERVICE) as AlarmManager
  val pi = notePI(ident, title, body, PendingIntent.FLAG_UPDATE_CURRENT) ?: return
  am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, System.currentTimeMillis() + (dt * 1000).toLong(), pi)
}
fun NoteCancel(ids: List<String>) {
  val am = APP.getSystemService(Context.ALARM_SERVICE) as AlarmManager
  for (id in ids) notePI(id, null, null, PendingIntent.FLAG_NO_CREATE)?.let { am.cancel(it); it.cancel() }
}
fun RemDrop(d: Drop) = gRemind[d.did] == true
fun RemItem(it: Item) = gRemind["i:" + it.iid] == true || gRemind[it.drop] == true
fun ScheduleDrop(d: Drop) {
  val its = gItems.filter { it.drop == d.did }
  val ids = arrayListOf(d.did + "-t", d.did + "-h"); for (i in its) { ids.add("i-${i.iid}-t"); ids.add("i-${i.iid}-h") }
  NoteCancel(ids)
  if (!gAlerts) return
  val dt = (d.date.time - System.currentTimeMillis()) / 1000.0; val pre = "$gBrandName — "
  if (gRemind[d.did] == true) {
    NoteSchedule(d.did + "-t", pre + d.name, "It's live. Go get it.", dt)
    if (dt - 3600 > 1) NoteSchedule(d.did + "-h", pre + d.name, "Drops in 1 hour.", dt - 3600)
    return
  }
  for (i in its) if (gRemind["i:" + i.iid] == true) {
    NoteSchedule("i-${i.iid}-t", pre + i.code, "${i.code} is live. Go get it.", dt)
    if (dt - 3600 > 1) NoteSchedule("i-${i.iid}-h", pre + i.code, "${i.code} drops in 1 hour.", dt - 3600)
  }
}
fun ScheduleAll() = gDrops.forEach { ScheduleDrop(it) }
fun ToggleRemDrop(d: Drop) {
  val on = gRemind[d.did] != true; gRemind[d.did] = on
  if (on) for (i in gItems) if (i.drop == d.did) gRemind.remove("i:" + i.iid)
  ScheduleDrop(d); Hap(2); Changed()
}
fun ToggleRemItem(it: Item) {
  val d = DropFor(it)
  if (gRemind[d.did] == true) gRemind[d.did] = false else { val k = "i:" + it.iid; gRemind[k] = gRemind[k] != true }
  ScheduleDrop(d); Hap(2); Changed()
}
fun RemCount() = gRemind.values.count { it }

fun BootData() { LoadData(); LoadState(); ResolveDark(); ScheduleAll(); SyncCatalog() }
