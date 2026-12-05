// ===== screens part 2: Drops, Saved, Bag =====
package com.londia.app

import android.graphics.Paint
import android.graphics.Rect
import kotlin.math.*

/// ascent, descent, cap height (points) of the display font at `sz`
fun DispMetrics(sz: Double): Triple<Double, Double, Double> {
  val p = Paint(); p.typeface = FONT_DISP; p.textSize = px(sz); val fm = p.fontMetrics; val r = Rect(); p.getTextBounds("H", 0, 1, r)
  return Triple(-fm.ascent / DENS.toDouble(), fm.descent / DENS.toDouble(), r.height() / DENS.toDouble())
}
fun DispWidth(t: String, sz: Double): Double { val p = Paint(); p.typeface = FONT_DISP; p.textSize = px(sz); return p.measureText(t.uppercase()) / DENS.toDouble() }

class DropsView : UV(), SettingsHost {
  val sv = UV(); var sorted: List<Drop> = emptyList()
  val slabs = ArrayList<UV>(); val ccs = ArrayList<UV>(); val ecs = ArrayList<UV>(); val builtLive = ArrayList<Boolean>()
  var expanded = 0; override var bottomInset = 0.0; val pnl = MakePanel(); var selInit = false
  var gM = 0.0; var gW = 0.0; var gCH = 0.0; var gEH = 0.0; var gG = 0.0
  private val ticker = object : Runnable { override fun run() { tick(); MAIN.postDelayed(this, 1000) } }
  init { bg = cPanel(); add(pnl); add(sv) }
  override fun onAttachedToWindow() { super.onAttachedToWindow(); MAIN.removeCallbacks(ticker); MAIN.postDelayed(ticker, 1000) }
  override fun onDetachedFromWindow() { super.onDetachedFromWindow(); MAIN.removeCallbacks(ticker) }
  override fun layoutSubviews() {
    val want = F(0, 20, bounds.w, bounds.h - 20 - bottomInset); pnl.frame = F(0, 8, bounds.w, bounds.h - 8)
    if (abs(sv.frame.w - want.w) > 1 || abs(sv.frame.h - want.h) > 1) { sv.frame = want; reload() }
  }
  fun itemsFor(d: Drop) = gItems.filter { it.drop == d.did }
  fun tick() { for ((q, d) in sorted.withIndex()) if (q < builtLive.size && (d.date.time <= System.currentTimeMillis()) != builtLive[q]) { reload(); return } }
  fun applyLayout(animated: Boolean) {
    val frames = ArrayList<Fr>(); var y = 4.0
    for (q in slabs.indices) { val f = F(gM, y, gW, if (q == expanded) gEH else gCH); frames.add(f); y += f.h + gG }
    for (q in slabs.indices) { val e = q == expanded; ccs[q].touchable = !e; ecs[q].touchable = e }
    if (!animated) { for (q in slabs.indices) { slabs[q].frame = frames[q]; val e = q == expanded; ccs[q].al = if (e) 0.0 else 1.0; ecs[q].al = if (e) 1.0 else 0.0 }; return }
    spring(0.62, 0.86) { for (q in slabs.indices) slabs[q].frame = frames[q] }
    for (q in slabs.indices) { val e = q == expanded; val cc = ccs[q]; val ec = ecs[q]; anim(0.22, delay = if (e) 0.16 else 0.0) { cc.al = if (e) 0.0 else 1.0; ec.al = if (e) 1.0 else 0.0 } }
  }
  override fun settingsPanel(): UV? = pnl
  override fun settingsRestore() { sv.al = 1.0; pnl.tf = Tf.identity }
  override fun settingsMode(on: Boolean) { anim(0.4) { sv.al = if (on) 0.0 else 1.0; pnl.tf = Tf.identity } }
  fun slabTap(q: Int) { if (q == expanded) return; Hap(1); expanded = q; applyLayout(true) }
  fun chipTap(v: UV, its: List<Item>, i: Int) {
    if (i >= its.size) return; Hap(1)
    anim(0.1, done = { spring(0.3, 0.55) { v.tf = Tf.identity }; OpenItem(its[i]) }) { v.tf = Tf.s(0.93) }
  }
  override fun reload() {
    val w = sv.frame.w; val H = sv.frame.h; if (w < 10 || H < 100) return
    sv.clearSubs()
    sorted = gDrops.sortedBy { it.date.time }; val N = sorted.size; if (N == 0) return
    if (!selInit) { val nd = NextDrop(); val ix = if (nd != null) sorted.indexOf(nd) else -1; expanded = max(0, if (ix < 0) N - 1 else ix); selInit = true }
    expanded = min(expanded, N - 1)
    slabs.clear(); ccs.clear(); ecs.clear(); builtLive.clear()
    val red = cRed()
    val M = 16.0; val g = 10.0; val bot = 12.0; val iw = w - 2 * M
    var ch = 100.0; var eh = H - 4 - bot - (N - 1) * ch - (N - 1) * g
    if (eh < 300 && N > 1) { ch = mx(80, ch - (300 - eh) / (N - 1)); eh = H - 4 - bot - (N - 1) * ch - (N - 1) * g }
    val maxEh = mx(420, H * 0.62); if (eh > maxEh) eh = maxEh
    val P = 18.0; gM = M; gW = iw; gCH = ch; gEH = eh; gG = g
    val bgs = listOf(Hex(0xD8D7D2), Hex(0x75746F), BLACK); val fgs = listOf(BLACK, WHITE, WHITE)
    for (q in 0 until N) {
      val d = sorted[q]; val its = itemsFor(d); val up = d.date.time > System.currentTimeMillis(); val ci = q % 3; val fg = fgs[ci]; val mt = Alpha(fg, 0.65)
      builtLive.add(!up)
      val sl = UV(); sl.bg = bgs[ci]; sl.corner = 28.0; sl.clips = true; sl.tagI = q; sv.add(sl); slabs.add(sl)
      val mon = if (up) Fmt("MMM", d.date).uppercase() else "LIVE"; val day = if (up) Fmt("d", d.date) else "NOW"; val tm = Fmt("h:mm a", d.date)
      // collapsed: giant date
      val cc = UV(); cc.frame = F(0, 0, iw, ch); cc.onTap = { slabTap(q) }; sl.add(cc); ccs.add(cc)
      val cn = Cap("${d.nick}  ·  $tm", 9.5, mt, LEFT); cn.frame = F(P, 14, iw - 2 * P - 90, 14); cc.add(cn)
      val cd = Disp("$mon $day", ch - 42, fg, LEFT); cd.fit = true; cd.minScale = 0.5; cd.frame = F(P, 26, iw - 2 * P - 70, ch - 34); cc.add(cd)
      // expanded: big date + piece codes
      val ec = UV(); ec.frame = F(0, 0, iw, eh); sl.add(ec); ecs.add(ec)
      val nmc = Cap("${d.nick}  ·  ${if (up) tm else "Shop now"}", 10.0, mt, LEFT); nmc.frame = F(P, P, iw - 2 * P - 56, 14); ec.add(nmc)
      val ml = Disp(mon, 54.0, fg, LEFT); ml.frame = F(P, P + 18, iw - 2 * P - 56, 56); ec.add(ml)
      val chipH = 66.0; val cg = 8.0; val chipsH = chipH * 2 + cg; val chipsY = eh - P - chipsH
      val areaT = P + 18 + 54; val areaB = chipsY - 12; val areaH = mx(60, areaB - areaT)
      val m100 = DispMetrics(100.0); val capR = m100.third / 100; val w100 = mx(10, DispWidth(day, 100.0))
      val ds = mn(areaH * 0.94 / capR, 100 * (iw - 2 * P) / w100); val m = DispMetrics(ds)
      val y0 = areaT + areaH / 2 + m.third / 2 - ds / 2 - (m.first - m.second) / 2
      val dl = Disp(day, ds, fg, CENTER); dl.frame = F(0, y0, iw, ds); ec.add(dl)
      val nc = min(5, its.size); val accC = if (ci == 2) WHITE else red; val accTxt = if (ci == 2) red else WHITE
      for (k in 0 until nc) {
        val r0 = if (k < 3) 0 else 1; val inRow = if (r0 == 0) min(3, nc) else nc - 3; val col = if (r0 == 0) k else k - 3
        val cwid = (iw - 2 * P - (inRow - 1) * cg) / inRow; val cx = P + col * (cwid + cg); val cy = chipsY + r0 * (chipH + cg)
        val remOn = RemItem(its[k]); val chip = UV(); chip.corner = chipH / 2; chip.bg = if (remOn) accC else Alpha(fg, 0.14); chip.frame = F(cx, cy, cwid, chipH)
        chip.onTap = { chipTap(chip, its, k) }
        val cl = Disp(its[k].code, 30.0, if (remOn) accTxt else fg, CENTER); cl.fit = true; cl.minScale = 0.5; cl.frame = F(6, 0, cwid - 12, chipH); chip.add(cl); ec.add(chip)
      }
      if (nc == 0) { val emp = Cap("No pieces assigned to this drop yet", 10.0, mt, CENTER); emp.lines = 0; emp.frame = F(P, chipsY + 4, iw - 2 * P, chipsH - 4); ec.add(emp) }
      if (up) {
        val on = RemDrop(d); val bs = 40.0; val bb = UV(); bb.corner = bs / 2; bb.frame = F(iw - P - bs, P - 4, bs, bs)
        val acc = if (ci == 2) WHITE else red; val onf = if (ci == 2) red else WHITE; var bfg = onf
        if (on) { bb.bg = CLEAR; bb.border = 2.5; bb.borderColor = acc; bfg = acc } else bb.bg = acc
        val bi = Sym(if (on) "bell.fill" else "bell", 15.0, bfg); bi.frame = F(0, 0, bs, bs); bb.add(bi)
        bb.onTap = { Hap(1); ToggleRemDrop(d); reload() }; ec.add(bb)
      }
    }
    applyLayout(false)
  }
}

// ---------- Saved ----------
class SavedView : UV(), SettingsHost {
  val sv = UScroll(false); val pnl = MakePanel(); override var bottomInset = 0.0
  init { bg = cPanel(); add(pnl); add(sv) }
  val isEmpty get() = gItems.none { IsSaved(it.iid) }
  fun wantSV(): Fr { val w = bounds.w; val h = bounds.h; if (isEmpty) { val ph = bottomInset + 280; return F(0, h - ph + 16, w, ph - 16) }; return F(0, 24, w, h - 24) }
  fun wantPnl(): Fr { val w = bounds.w; val h = bounds.h; if (isEmpty) { val ph = bottomInset + 280; return F(0, h - ph, w, ph) }; return F(0, 8, w, h - 8) }
  override fun layoutSubviews() { val want = wantSV(); pnl.frame = wantPnl(); if (abs(sv.frame.w - want.w) > 1 || abs(sv.frame.h - want.h) > 1) { sv.frame = want; reload() } }
  override fun settingsPanel(): UV? = pnl
  override fun settingsRestore() { sv.al = 1.0; pnl.tf = Tf.identity }
  override fun settingsMode(on: Boolean) { anim(0.4) { sv.al = if (on) 0.0 else 1.0; pnl.tf = Tf.identity } }
  override fun reload() {
    val w = bounds.w; if (w < 10) return
    sv.clearSubs()
    val want = wantSV(); val wp = wantPnl(); sv.scrollEnabled = false
    if (sv.frame != want) { if (sv.frame.h > 1 && isAttachedToWindow) spring(0.55, 0.86) { sv.frame = want; pnl.frame = wp } else { sv.frame = want; pnl.frame = wp } }
    val its = gItems.filter { IsSaved(it.iid) }; val n = its.size; val compact = n > 4
    var y: Double
    val a = Disp("Saved", if (compact) 44.0 else 76.0, cInk(), LEFT); val b = Disp(Pad(n), if (compact) 44.0 else 76.0, cRed(), LEFT)
    if (n == 0) {
      val h = want.h - bottomInset; val y0 = mx(10, (h - 224) / 2)
      a.align = CENTER; b.align = CENTER; a.frame = F(20, y0, w - 40, 66); b.frame = F(20, y0 + 66, w - 40, 66); sv.add(a); sv.add(b)
      val e = Plain("Tap the heart on any piece\nto keep it here.", FONT_SEMI, 15.0, cMute(), CENTER); e.lines = 0; e.frame = F(30, y0 + 146, w - 60, 56); sv.add(e)
      sv.contentH = want.h; sv.setOffset(0.0); return
    }
    if (compact) { a.frame = F(20, 0, w - 40, 50); b.frame = F(20, 0, w - 40, 50); b.align = RIGHT; y = 58.0 } else { a.frame = F(20, 0, w - 40, 66); b.frame = F(20, 66, w - 40, 66); y = 140.0 }
    sv.add(a); sv.add(b)
    val AH = want.h - bottomInset - 8 - y; var cols = 5; var cw = 0.0; var cellH = 0.0; val gap = 10.0
    for (c in 2..5) {
      val cwc = (w - 40 - (c - 1) * gap) / c; val lh = if (cwc >= 110) 58.0 else 32.0; val chh = cwc * 0.9 + lh + 8; val rows = (n + c - 1) / c
      if (rows * chh - 8 <= AH || c == 5) { cols = c; cw = cwc; cellH = chh; break }
    }
    val full = cw >= 110; val lh = if (full) 58.0 else 32.0
    val rowsTotal = (n + cols - 1) / cols; val contentH = y + rowsTotal * cellH + bottomInset + 8
    for ((k, i) in its.withIndex()) {
      val x = 20 + (k % cols) * (cw + gap); val cy = y + (k / cols) * cellH
      val c = UV(); c.frame = F(x, cy, cw, cw * 0.9 + lh); c.onTap = { OpenItem(i) }
      val iv = UImg(TrimImg(Img(i.iid, "med"))); iv.frame = F(0, 0, cw, cw * 0.9); iv.touchable = false; c.add(iv)
      val fs = mn(26, cw * 0.24); val cd = Disp(i.code, fs, cInk(), LEFT); cd.frame = F(0, cw * 0.9 + 2, cw, fs + 4); c.add(cd)
      if (full) { val s = Cap("${Kind(i)} · ${Money(i.price)} · ${if (IsLive(i)) "Out now" else "Drops ${DateShort(DropFor(i).date)}"}", 8.5, cMute(), LEFT); s.lines = 2; s.frame = F(0, cw * 0.9 + 32, cw, 24); c.add(s) }
      val hs = mn(36, cw * 0.3); val hb = IconBtn("heart.fill", 17.0, cRed()) { ToggleSaved(i.iid) }; hb.frame = F(cw - hs, 0, hs, hs); c.add(hb)
      sv.add(c)
    }
    sv.contentH = max(want.h, contentH); sv.scrollEnabled = contentH > want.h + 1
  }
}

// ---------- Bag ----------
class BagView : UV(), SettingsHost {
  var builtW = 0.0; var builtH = 0.0; val sv = UScroll(false); val pnl = MakePanel(); override var bottomInset = 0.0
  init { bg = cPanel(); add(pnl); add(sv) }
  fun wantPnl(): Fr { val w = bounds.w; val h = bounds.h; if (gBag.isEmpty()) { val ph = bottomInset + 280; return F(0, h - ph, w, ph) }; return F(0, 8, w, h - 8) }
  override fun layoutSubviews() { pnl.frame = wantPnl(); if (abs(bounds.w - builtW) > 1 || abs(bounds.h - builtH) > 1) reload() }
  override fun settingsPanel(): UV? = pnl
  override fun settingsRestore() { for (v in subs) if (v !== pnl && v.tagI != 991) v.al = 1.0; pnl.tf = Tf.identity }
  override fun settingsMode(on: Boolean) { anim(0.4) { for (v in subs) if (v !== pnl && v.tagI != 991) v.al = if (on) 0.0 else 1.0; pnl.tf = Tf.identity } }
  override fun reload() {
    val w = bounds.w; val H = bounds.h; if (w < 10 || H < 100) return
    val off = sv.offY
    for (v in subs.filter { it.tagI == 800 }) v.removeFromSuperview(); sv.clearSubs(); builtW = bounds.w; builtH = bounds.h
    val top = 26.0; val empty = gBag.isEmpty(); val wp = wantPnl()
    if (pnl.frame != wp) { if (pnl.frame.h > 1 && isAttachedToWindow) spring(0.55, 0.86) { pnl.frame = wp } else pnl.frame = wp }
    val hl = ULabel(); hl.tagI = 800; hl.face = FONT_DISP; hl.size = 56.0; hl.runs = listOf("YOUR " to cInk(), "BAG" to cRed()); hl.frame = F(20, top, w - 40, 62); hl.touchable = false; add(hl)
    if (empty) {
      sv.hidden = true; hl.align = CENTER; val cy = wp.y + (280 - 110) / 2; hl.frame = F(20, cy, w - 40, 62)
      val e = Plain("Pieces you add will wait here.", FONT_SEMI, 15.0, cMute(), CENTER); e.tagI = 800; e.lines = 0; e.frame = F(30, cy + 70, w - 60, 40); add(e)
      withTag(991)?.let { front(it) }; return
    }
    sv.hidden = false; val footH = 150.0; val fb = H - bottomInset - 8; val fy = fb - footH; val st = top + 66
    val ln = Line(); ln.tagI = 800; ln.frame = F(20, fy, w - 40, 0.5); add(ln)
    val sc = Cap("Subtotal", 10.0, cMute(), LEFT); sc.tagI = 800; sc.frame = F(20, fy + 36, 120, 16); add(sc)
    val sp = Disp(Money(BagTotal()), 48.0, cInk(), RIGHT); sp.tagI = 800; sp.frame = F(w - 20 - 200, fy + 14, 200, 52); add(sp)
    val co = Btn("Checkout", cRed(), WHITE, 12.0) { Toast("Checkout connects next"); Hap(2) }; co.tagI = 800; co.corner = 28.0; co.frame = F(20, fb - 56, w - 40, 56); add(co)
    sv.frame = F(0, st, w, fy - st - 4); var y = 0.0; val nB = gBag.size; val AH = fy - st - 4
    val rh = mx(56, mn(100, AH / max(1, nB))); val rs = rh / 100; val im = mn(84, rh - 14); val tx = 20 + im + 12; val bs = mx(24, 30 * rs)
    for ((k, d) in gBag.withIndex()) {
      val it = ItemById(d.id) ?: continue; val q = d.q
      val iv = UImg(Img(it.iid, "thumb")); iv.frame = F(20, y + (rh - im) / 2, im, im); sv.add(iv)
      val c = Disp(it.code, 30 * rs + 2, cInk(), LEFT); c.frame = F(tx, y + (rh - bs - 34 * rs) / 2, w - tx - 100, 32 * rs + 4); sv.add(c)
      val s2 = Cap("${Kind(it)} · size ${d.size}", 9.5, cMute(), LEFT); s2.frame = F(tx, c.frame.maxY, w - tx - 100, 14); sv.add(s2)
      val p = Disp(Money(it.price * q), 28 * rs + 2, cInk(), RIGHT); p.frame = F(w - 20 - 90, c.frame.y, 90, 32 * rs + 4); sv.add(p)
      val by = s2.frame.maxY + 4
      val mB = Btn("−", cSoft(), cInk(), 16.0) { BagQty(k, -1) }; mB.corner = bs / 2; mB.frame = F(tx, by, bs, bs); sv.add(mB)
      val ql = Disp("$q", 20 * rs + 2, cInk(), CENTER); ql.frame = F(tx + bs + 2, by, bs, bs); sv.add(ql)
      val pl = Btn("+", cSoft(), cInk(), 16.0) { BagQty(k, 1) }; pl.corner = bs / 2; pl.frame = F(tx + 2 * bs + 4, by, bs, bs); sv.add(pl)
      y += rh
    }
    sv.contentH = y; sv.scrollEnabled = y > AH + 1
    sv.setOffset(min(off, max(0.0, y - AH)))
    withTag(991)?.let { front(it) }
  }
}
