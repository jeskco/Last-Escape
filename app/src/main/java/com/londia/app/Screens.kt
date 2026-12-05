// ===== screens: Shop feed + Index deck (port of the iOS classic screens) =====
package com.londia.app

import android.graphics.Bitmap
import android.graphics.Canvas
import kotlin.math.*

interface SettingsHost {
  var bottomInset: Double
  fun settingsPanel(): UV?
  fun settingsRestore()
  fun settingsMode(on: Boolean)
  fun reload()
}
val SettingsHost.view: UV get() = this as UV

/// tinted rounded-top panel behind most tabs (the iOS blur panel)
fun MakePanel(): UV { val pn = UV(); pn.corner = 34.0; pn.topCornersOnly = true; pn.clips = true; pn.touchable = false; pn.bg = cTint(); return pn }

/// cross-dissolves a view's contents (UIView.transition .transitionCrossDissolve)
fun CrossFade(v: UV, dur: Double, change: () -> Unit) {
  if (v.width <= 0 || v.height <= 0 || !v.isAttachedToWindow) { change(); return }
  val b = try { Bitmap.createBitmap(v.width, v.height, Bitmap.Config.ARGB_8888) } catch (e: Throwable) { null }
  if (b == null) { change(); return }
  v.draw(Canvas(b)); change()
  val o = UImg(b); o.fill = true; o.touchable = false; v.add(o); noAnim { o.frame = v.bounds }
  anim(dur, done = { o.removeFromSuperview() }) { o.al = 0.0 }
}

fun StyleCTA(b: UBtn, it: Item) {
  if (IsLive(it)) { b.bg = cRed(); RetitleBtn(b, "Add to bag", 11.5, WHITE); return }
  if (RemItem(it)) { b.bg = cSoft(); RetitleBtn(b, "Reminder set", 11.5, cInk()) }
  else { b.bg = cRed(); RetitleBtn(b, "Remind me · ${DateShort(DropFor(it).date)}", 11.5, WHITE) }
}
fun CTAAction(it: Item) { if (IsLive(it)) { AddBag(it.iid, gSize); Hap(2) } else ToggleRemItem(it) }
fun StyleHeartL(b: UBtn, on: Boolean) = b.setIcon(if (on) "heart.fill" else "heart", 30.0, if (on) cRed() else cInk())
fun StyleHeart(b: UBtn, on: Boolean) = b.setIcon(if (on) "heart.fill" else "heart", 17.0, if (on) cRed() else cInk())

fun SilImg(k: Int): Bitmap? { val n = listOf("", "sil_tee.png", "sil_hoodie.png", "sil_pants.png"); return if (k in 1..3) BundleImg(n[k]) else null }
fun SilSize(k: Int): Pair<Double, Double> { val i = SilImg(k) ?: return Pair(0.0, 0.0); val w = i.width / 3.0; val h = i.height / 3.0; val sc = min(30 / h, 46 / w); return Pair(w * sc, h * sc) }

// ---------- Feed ----------
fun InnInk() = Dyn(Hex(0x161615), WHITE)
class FeedCard(var item: Item) : UV() {
  val code = Disp(item.code, 80.0, InnInk(), LEFT); val sub = Cap(SubLine(item), 10.0, Alpha(InnInk(), 0.6), LEFT); val price = Disp(Money(item.price), 38.0, cRed(), RIGHT)
  val nameL = Plain(DescFor(item), FONT_MED, 15.0, Alpha(InnInk(), 0.85))
  var openState = false; var setOpen = false; var inset = 0.0
  val heart = IconBtn("heart", 30.0, InnInk(), null); val dock = UV(); val tint = UV(); val cta: UBtn
  init {
    dock.corner = 34.0; dock.topCornersOnly = true; dock.clips = true; add(dock)
    tint.touchable = false; tint.bg = cTint(); dock.add(tint)
    code.fit = true; code.minScale = 0.5; dock.add(code); dock.add(sub)
    price.fit = true; price.minScale = 0.3; dock.add(price)
    heart.onTap = { ToggleSaved(item.iid) }; dock.add(heart)
    cta = Btn("", cRed(), WHITE, 11.5) { CTAAction(item) }; dock.add(cta)
    nameL.lines = 3; nameL.al = 0.0; dock.add(nameL)
    refresh()
  }
  fun showItem(it: Item) { item = it; code.text = it.code.uppercase(); SetCap(sub, SubLine(it), 10.0, Alpha(InnInk(), 0.6)); price.text = Money(it.price).uppercase(); nameL.text = DescFor(it); refresh() }
  fun refresh() {
    val on = IsSaved(item.iid)
    heart.setIcon(if (on) "heart.fill" else "heart", 30.0, if (on) cRed() else InnInk())
    if (IsLive(item)) { cta.bg = cRed(); RetitleBtn(cta, "Add to bag", 11.5, WHITE) }
    else if (RemItem(item)) { cta.bg = Dyn(White(0.0, 0.1), White(1.0, 0.16)); RetitleBtn(cta, "Reminder set", 11.5, InnInk()) }
    else { cta.bg = cRed(); RetitleBtn(cta, "Remind me · ${DateShort(DropFor(item).date)}", 11.5, WHITE) }
  }
  override fun layoutSubviews() {
    val w = bounds.w; var h = bounds.h; val fullH = h; h -= inset; val cf = mn(84, h * 0.17)
    if (setOpen) { dock.frame = F(0, 0, w, fullH); tint.frame = dock.bounds; return }
    if (openState) {
      val eh = h; val dw = w; val P = 18.0; val B = 48.0; val by = eh - 24 - B; val cs = 60.0; val pw = 104.0; val infoH = cs * 1.08 + 6 + 66
      val iy = 22.0; val ih2 = mx(100, by - 12 - infoH - iy); val r = iy + ih2 + 4
      dock.frame = F(0, 0, dw, fullH); tint.frame = dock.bounds
      code.size = cs; code.frame = F(P, r, dw - 2 * P - pw - 6, cs * 1.08); price.size = cs; price.frame = F(dw - P - pw, r, pw, cs * 1.08)
      nameL.frame = F(P + 2, r + cs * 1.08 + 6, dw - 2 * P - 4, 66); sub.frame = F(P + 2, r + cs * 1.08 + 38, dw - 2 * P, 16)
      heart.frame = F(dw - P - B, by, B, B); heart.corner = B / 2; cta.frame = F(P, by, dw - 2 * P - B - 8, B); cta.corner = B / 2
      return
    }
    nameL.frame = F(18, 0, 10, 10)
    val bottom = cf + 142; val ih = mx(80, h - 4 - bottom); val top = 4 + ih + 4; val bh = h - top
    dock.frame = F(0, top, w, fullH - top)
    val dw = w; val P = 18.0; val B = 48.0; val by = bh - 24 - B
    tint.frame = F(0, 0, w, fullH - top)
    heart.frame = F(dw - P - B, by, B, B); heart.corner = B / 2
    cta.frame = F(P, by, dw - 2 * P - B - 8, B); cta.corner = B / 2
    val sy = by - 8 - 16; sub.frame = F(P + 2, sy, dw - 2 * P, 16)
    val pw = 104.0; val ty = 12.0; val ch = sy - 4 - ty; val cs = mn(cf, ch / 1.08)
    code.size = cs; code.frame = F(P, ty + (ch - cs * 1.08) / 2, dw - 2 * P - pw - 6, cs * 1.08)
    price.align = RIGHT; price.size = cs; price.frame = F(dw - P - pw, ty + (ch - cs * 1.08) / 2, pw, cs * 1.08)
  }
}

fun FeedImgRect(w: Double, h: Double, open: Boolean): Fr {
  val cf = mn(84, h * 0.17)
  if (open) { val B = 48.0; val by = h - 24 - B; val cs = 60.0; val infoH = cs * 1.08 + 6 + 66; val iy = 22.0; val ih2 = mx(100, by - 12 - infoH - iy); return F(22, iy, w - 44, ih2) }
  val bottom = cf + 142; val ih = mx(80, h - 4 - bottom); return F(20, 4, w - 56, ih)
}
class FeedPage(val item: Item) : UV() {
  val iv = UImg(TrimImg(Img(item.iid, "med"))); var openState = false; var inset = 0.0; var onTapPage: (() -> Unit)? = null
  init { iv.onTap = { onTapPage?.invoke() }; add(iv) }
  override fun layoutSubviews() { iv.frame = FeedImgRect(bounds.w, bounds.h - inset, openState) }
}

class FeedView : UV(), SettingsHost {
  var card: FeedCard? = null; var exOpen = false; override var bottomInset = 0.0; var cat = "All"; var list: List<Item> = emptyList(); val chips = ArrayList<UBtn>()
  val bar = UV(); val barTint = UV(); val dot = UV(); val pages = UScroll(false)
  val pgs = ArrayList<FeedPage>(); var cur = 0
  val hd = UV(); val win = UV()
  val cats = listOf("All", "Tees", "Hoodies", "Pants")
  val sils = HashMap<Int, UImg>()
  init {
    for (i in 0 until 4) { val b = UBtn(); b.pressStyle = 0; b.clips = false; b.tagI = i; b.onTap = { chip(i) }; add(b); chips.add(b) }
    bar.clips = true; bar.touchable = false; insert(bar, 0)
    barTint.bg = cPanel(); bar.add(barTint)
    dot.corner = 1.5; dot.touchable = false; insertBelow(dot, chips[0])
    pages.paging = true; pages.onScroll = { scrolled() }
    hd.clips = true; add(hd); win.clips = true; hd.add(win); win.add(pages)
    rebuild()
  }
  fun chip(i: Int) {
    val c = cats[i]; if (c == cat) return
    cat = c; cur = 0; Hap(1); val old = dot.frame; rebuild(); setNeedsLayout(); layoutIfNeeded(); val nf = dot.frame
    if (old.w > 1) { noAnim { dot.frame = old }; spring(0.34, 0.82) { dot.frame = nf } }
  }
  fun rebuild() {
    var l = gItems.filter { cat == "All" || it.cat == cat }
    if (cat == "All") {
      val by = linkedMapOf("Tees" to ArrayList<Item>(), "Hoodies" to ArrayList(), "Pants" to ArrayList())
      for (i in l) by[i.cat]?.add(i)
      val maxN = by.values.maxOfOrNull { it.size } ?: 0; val o = ArrayList<Item>()
      for (k in 0 until maxN) for (c in listOf("Hoodies", "Tees", "Pants")) { val a = by[c]; if (a != null && k < a.size) o.add(a[k]) }
      o.addAll(l.filter { it.cat !in listOf("Tees", "Hoodies", "Pants") })
      l = o
    }
    list = l
    pgs.forEach { it.removeFromSuperview() }; pgs.clear()
    for (i in l) { val p = FeedPage(i); p.onTapPage = { toggleEx() }; pages.add(p); pgs.add(p) }
    if (card == null && l.isNotEmpty()) { val c = FeedCard(l[0]); hd.insertBelow(c, win); card = c }
    exOpen = false; chips.forEach { it.al = 1.0 }; dot.al = 1.0; pages.scrollEnabled = true
    card?.openState = false; card?.nameL?.al = 0.0; card?.sub?.al = 1.0
    for (k in chips.indices) {
      val on = cats[k] == cat
      if (k == 0) styleAll()
      else { val iv = sils.getOrPut(k) { UImg().also { it.touchable = false; chips[k].add(it) } }; iv.bmp = SilImg(k); iv.tint = if (on) InnInk() else Alpha(InnInk(), 0.45) }
    }
    dot.bg = cRed()
  }
  fun styleAll() {
    val on = cat == "All"; val t = chips[0].title
    t.text = "ALL"; t.face = FONT_DISP; t.size = 27.0; t.kern = 0.7 / 27; t.color = if (on) InnInk() else Alpha(InnInk(), 0.45)
  }
  fun showItem(iid: String) {
    if (cat != "All") { cat = "All"; cur = 0; rebuild() }
    setNeedsLayout(); layoutIfNeeded()
    val idx = list.indexOfFirst { it.iid == iid }; if (idx < 0) return
    val ph = pages.frame.h
    if (exOpen) { if (idx != cur) { cur = idx; pages.setOffset(ph * idx); updateMeta() }; return }
    pages.scrollEnabled = true; cur = idx; pages.setOffset(ph * idx); updateMeta()
    after(0.3) { expandTo(true) }
  }
  fun toggleEx() { Hap(1); expandTo(!exOpen) }
  override fun settingsPanel(): UV? = card?.dock
  fun applySettings(on: Boolean) {
    val cd = card ?: return
    cd.setOpen = on; val ex = exOpen
    cd.setNeedsLayout(); cd.layoutIfNeeded(); cd.dock.tf = Tf.identity
    pages.al = if (on) 0.0 else 1.0; chips.forEach { it.al = if (on || ex) 0.0 else 1.0 }; dot.al = if (on || ex) 0.0 else 1.0
    val a = if (on) 0.0 else 1.0; cd.code.al = a; cd.price.al = a; cd.heart.al = a; cd.cta.al = a
    cd.sub.al = if (on) 0.0 else if (ex) 0.0 else 1.0; cd.nameL.al = if (on) 0.0 else if (ex) 1.0 else 0.0
  }
  override fun settingsRestore() = applySettings(false)
  override fun settingsMode(on: Boolean) { spring(0.55, 0.86) { applySettings(on) } }
  fun updatePass() { val ph = pages.frame.h; val r = FeedImgRect(pages.frame.w, ph - bottomInset, exOpen); pages.passY = r.maxY + (if (exOpen) 0 else 4) }
  fun windowFrame(open: Boolean): Fr {
    val pwh = bounds.h - 66; val wc = FeedImgRect(bounds.w, pwh - bottomInset, false).maxY + 4
    return F(0, 66, bounds.w, if (open) pwh else wc)
  }
  fun expandTo(o: Boolean) {
    val cd = card ?: return; if (pgs.isEmpty()) return
    exOpen = o; pages.scrollEnabled = !o; updatePass()
    val pg = pgs[max(0, min(cur, pgs.size - 1))]
    spring(0.78, 0.95) {
      win.frame = windowFrame(o)
      cd.openState = o; cd.setNeedsLayout(); cd.layoutIfNeeded(); pg.openState = o; pg.setNeedsLayout(); pg.layoutIfNeeded()
      chips.forEach { it.al = if (o) 0.0 else 1.0 }; dot.al = if (o) 0.0 else 1.0
    }
    anim(0.4, delay = if (o) 0.22 else 0.0, curve = Curves.easeOut) { cd.nameL.al = if (o) 1.0 else 0.0; cd.sub.al = if (o) 0.0 else 1.0 }
  }
  fun syncCard() {
    val cd = card ?: return; if (list.isEmpty()) return
    val it = list[max(0, min(cur, list.size - 1))]
    if (cd.item.iid != it.iid) CrossFade(cd, 0.22) { cd.showItem(it) } else cd.showItem(it)
  }
  override fun reload() { card?.refresh(); updateMeta() }
  fun updateMeta() { if (list.isEmpty()) return; styleAll(); syncCard() }
  override fun layoutSubviews() {
    val w = bounds.w; val h = bounds.h
    bar.frame = F(0, 0, w, h); barTint.frame = F(0, 0, w, h)
    val cw = w / 4
    for (k in chips.indices) {
      chips[k].frame = F(k * cw, 14, cw, 48); val on = cats[k] == cat
      if (k > 0) { val z = SilSize(k); sils[k]?.frame = F((cw - z.first) / 2, (52 - z.second) / 2 - 2, z.first, z.second) }
      if (on) dot.frame = F(k * cw + (cw - 30) / 2, 62 - 6, 30, 3)
    }
    val py = 66.0; val ph = h - py
    hd.frame = F(0, 0, w, h); pages.frame = F(0, 0, w, ph); win.frame = windowFrame(exOpen)
    chips.forEach { front(it) }; front(dot)
    pages.contentH = ph * pgs.size
    card?.inset = bottomInset; card?.frame = F(0, py, w, ph)
    for ((k, p) in pgs.withIndex()) { p.inset = bottomInset; p.frame = F(0, ph * k, w, ph) }
    updatePass()
    pages.setOffset(ph * cur)
    updateMeta()
  }
  fun scrolled() {
    val ph = pages.frame.h; if (ph < 1 || list.isEmpty()) return
    val i = max(0, min((pages.offY / ph).roundToInt(), list.size - 1))
    if (i != cur) { cur = i; Hap(1); updateMeta() }
  }
}

// ---------- Index (deck, vertical pages) ----------
class IndexView : UV(), SettingsHost {
  var ex = false; var pnl = UV(); val dDesc = Plain("", FONT_MED, 15.0, Alpha(cInk(), 0.8)); var vb: UBtn? = null
  var gPY0 = 0.0; var gDTop = 0.0; var gDh = 0.0; var gDhE = 0.0; var gTextY = 0.0; var gTextYE = 0.0
  override var bottomInset = 0.0; var gBtnY = 0.0; var gBtnYc = 0.0; var gDTopE = 0.0; var gPnlE = 0.0
  var sel = 0; var num = ULabel(); var of = ULabel(); var heart: UBtn? = null; var builtW = 0.0; var builtH = 0.0
  var deck: UScroll? = null; var code = ULabel(); val segs = ArrayList<UV>(); val segBtns = ArrayList<UV>(); val grp = ArrayList<ULabel>(); var curI = -1; var pageH = 1.0
  var deckCount = 0
  val count get() = gItems.size
  override fun reload() {
    if (count != deckCount) { builtW = 0.0; setNeedsLayout(); return }
    val h = heart ?: return; if (curI < 0 || curI >= count) return
    val it = gItems[curI]; StyleHeartL(h, IsSaved(it.iid)); code.text = it.code.uppercase()
    if (ex) { vb?.let { StyleCTA(it, gItems[curI]) }; dDesc.text = DescFor(it) }
  }
  fun expandTo(o: Boolean) {
    val deck = deck ?: return; val vb = vb ?: return; if (curI < 0 || curI >= count || o == ex) return
    ex = o; val it = gItems[curI]; val W = bounds.w; val FH = bounds.h
    if (o) { dDesc.text = DescFor(it); StyleCTA(vb, it) } else { vb.bg = cRed(); RetitleBtn(vb, "View", 11.5, WHITE) }
    deck.scrollEnabled = !o; code.align = if (o) LEFT else CENTER; val dh = if (o) gDhE else gDh; pageH = dh
    spring(0.78, 0.95) {
      pnl.frame = if (o) F(0, gPnlE, W, FH - gPnlE) else F(0, gPY0, W, FH - gPY0)
      deck.frame = F(0, if (o) gDTopE else gDTop, W, dh); deck.contentH = dh * deckCount
      for (v in deck.subs) if (v is UImg) v.frame = F(0, v.tagI * dh, W, dh)
      code.frame = F(if (o) 18 else 20, if (o) gTextYE else gTextY, W - 40, if (o) 65 else 60)
      heart?.frame = if (o) F(W - 18 - 48, gBtnY, 48, 48) else F(W - 16 - 64, 13, 64, 64)
      vb.frame = if (o) F(18, gBtnY, W - 36 - 56, 48) else F(20, gBtnYc, W - 40, 52)
    }
    deck.setOffset(max(0, min(deckCount - 1, curI)) * dh)
    anim(0.4, delay = if (o) 0.22 else 0.0, curve = Curves.easeOut) {
      dDesc.al = if (o) 1.0 else 0.0; num.al = if (o) 0.0 else 1.0; of.al = if (o) 0.0 else 1.0
      grp.forEach { g -> g.al = if (o) 0.0 else 1.0 }; segBtns.forEach { s -> s.al = if (o) 0.0 else 1.0 }
    }
  }
  override fun settingsPanel(): UV? = pnl
  fun applySettings(on: Boolean) {
    val W = bounds.w; val FH = bounds.h
    pnl.frame = if (on) F(0, 0, W, FH) else if (ex) F(0, gPnlE, W, FH - gPnlE) else F(0, gPY0, W, FH - gPY0); pnl.tf = Tf.identity
    for (v in subs) if (v !== pnl && v.tagI != 991) v.al = if (on) 0.0 else 1.0
    if (!on) { dDesc.al = if (ex) 1.0 else 0.0; num.al = if (ex) 0.0 else 1.0; of.al = if (ex) 0.0 else 1.0; grp.forEach { it.al = if (ex) 0.0 else 1.0 }; segBtns.forEach { it.al = if (ex) 0.0 else 1.0 } }
  }
  override fun settingsRestore() = applySettings(false)
  override fun settingsMode(on: Boolean) { spring(0.55, 0.86) { applySettings(on) } }
  fun deckGo(i: Int, a: Boolean) { deck?.setOffset(max(0, min(deckCount - 1, i)) * pageH, a) }
  fun deckCard(k: Int) { if (k == curI) { Hap(1); expandTo(!ex) } else if (!ex) { Hap(1); deckGo(k, true) } }
  fun deckOpen() { if (curI < 0 || curI >= count) return; if (ex) CTAAction(gItems[curI]) else { Hap(1); expandTo(true) } }
  fun deckFx() {
    val deck = deck ?: return; if (pageH < 1 || deckCount <= 0) return
    val n = cl((deck.offY / pageH).roundToInt().toDouble(), 0.0, (deckCount - 1).toDouble()).toInt(); if (n == curI || n >= count) return
    val first = curI < 0; curI = n; sel = n; val it = gItems[n]
    if (!first && (deck.isDragging || deck.isDecelerating)) Hap(1)
    num.text = Pad(n + 1); heart?.let { StyleHeartL(it, IsSaved(gItems[n].iid)) }
    code.text = it.code.uppercase()
    for ((k, s) in segs.withIndex()) s.bg = if (k == n) cRed() else if (k / 5 == n / 5) cInk() else cLine()
    for ((k, g) in grp.withIndex()) g.color = if (k == n / 5) cInk() else cMute()
  }
  fun buildDeck() {
    val W = bounds.w; var H = bounds.h; val FH = H; H -= bottomInset; bg = cPanel()
    val n = count; deckCount = n
    val keep = max(0, min(n - 1, sel)); ex = false; clearSubs(); curI = -1; builtW = bounds.w; builtH = bounds.h
    segs.clear(); segBtns.clear(); grp.clear()
    num = Disp(Pad(keep + 1), 64.0, cInk(), LEFT); num.frame = F(20, 16, 90, 58); add(num)
    of = Cap("/ $n", 11.0, cMute(), LEFT); of.frame = F(20 + num.textWidth() + 4, 50, 60, 16); add(of)
    val ht = IconBtn("heart", 30.0, cInk(), null); ht.frame = F(W - 16 - 64, 13, 64, 64); ht.onTap = { if (curI in 0 until count) ToggleSaved(gItems[curI].iid) }; add(ht); heart = ht
    val bot = H - 14; val btnY = bot - 52; val tickY = btnY - 26; val grpY = tickY - 18; val dTop = 50.0; val cfI = mn(84, (H - 66) * 0.17); val pyF = H - cfI - 138
    val textY = pyF + 22; val dh = mx(130, pyF - 4 - dTop)
    val pn = MakePanel(); pn.frame = F(0, pyF, W, FH - pyF); pnl = pn; gPY0 = pyF; insert(pn, 0)
    pageH = dh
    val dk = UScroll(false); deck = dk; dk.onScroll = { deckFx() }; dk.paging = true; dk.frame = F(0, dTop, W, dh); clips = true
    gDTop = dTop; gDh = dh; gTextY = textY; dk.contentH = dh * n; add(dk)
    front(num); front(of); front(ht)
    for (k in 0 until n) {
      val iv = UImg(TrimImg(Img(gItems[k].iid, "med"))); iv.tagI = k; iv.frame = F(0, k * dh, W, dh)
      iv.onTap = { deckCard(k) }; dk.add(iv)
    }
    code = Disp("", 56.0, cInk(), CENTER); code.fit = true; code.frame = F(20, textY, W - 40, 60); add(code)
    run {
      val py = 66.0; val eh = H - py; val B = 48.0; val by = eh - 24 - B; val cs = 60.0; val infoH = cs * 1.08 + 6 + 66; val iy = 22.0; val ih2 = mx(100, by - 12 - infoH - iy); val r = iy + ih2 + 4
      gBtnY = py + by; gBtnYc = btnY; gDTopE = py + iy; gDhE = ih2; gTextYE = py + r; gPnlE = py
      dDesc.color = Alpha(cInk(), 0.8); dDesc.align = LEFT; dDesc.lines = 2
      dDesc.frame = F(20, py + r + cs * 1.08 + 6, W - 40, 66); dDesc.al = 0.0; add(dDesc)
    }
    val gg = 14.0; val gw = (W - 40 - 2 * gg) / 3; val sg = 3.0; val sw = (gw - 4 * sg) / 5; val gn = listOf("Tees", "Hoodies", "Pants")
    for (g in 0 until 3) {
      val gl = Cap(gn[g], 9.0, cMute(), LEFT); gl.frame = F(20 + g * (gw + gg), grpY, gw, 14); add(gl); grp.add(gl)
      for (k in 0 until 5) {
        val gi = g * 5 + k; if (gi >= n) break
        val hb = UV(); hb.tagI = 900 + gi; hb.frame = F(20 + g * (gw + gg) + k * (sw + sg), tickY - 12, sw + sg, 30)
        hb.onTap = { Hap(1); deckGo(gi, true) }; add(hb); segBtns.add(hb)
        val sv = UV(); sv.touchable = false; sv.frame = F(0, 13, sw, 3); sv.corner = 1.5; hb.add(sv); segs.add(sv)
      }
    }
    val b = Btn("View", cRed(), WHITE, 11.5) { deckOpen() }; b.corner = 26.0; b.frame = F(20, btnY, W - 40, 52); add(b); vb = b
    sel = keep; refreshDeck()
    onMain { refreshDeck() }
  }
  fun refreshDeck() {
    val deck = deck ?: return; if (deck.isDragging || deck.isDecelerating) return
    deck.setOffset(max(0, min(deckCount - 1, sel)) * pageH); curI = -1; deckFx()
  }
  override fun onAttachedToWindow() { super.onAttachedToWindow(); refreshDeck() }
  override fun layoutSubviews() {
    val w = bounds.w; val h = bounds.h; if (w < 10 || h < 10) return
    if (abs(w - builtW) > 1 || abs(h - builtH) > 1 || deckCount != count) buildDeck() else refreshDeck()
  }
}
