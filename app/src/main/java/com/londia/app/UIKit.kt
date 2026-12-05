// ===== a small UIKit-style layer for Android =====
// Frames in points, layoutSubviews, UIView.animate-style spring/ease animations, paging scroll views,
// auto-fitting labels and press-able buttons, so the iOS screens translate almost line for line.
package com.londia.app

import android.animation.TimeInterpolator
import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.content.Context
import android.graphics.*
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.Looper
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
import android.view.MotionEvent
import android.view.VelocityTracker
import android.view.View
import android.view.ViewConfiguration
import android.view.ViewGroup
import android.view.ViewOutlineProvider
import android.widget.OverScroller
import kotlin.math.*

lateinit var APP: Context
var DENS = 1f
fun px(v: Double): Float = (v * DENS).toFloat()
fun ipx(v: Double): Int = (v * DENS).roundToInt()
fun mn(a: Number, b: Number): Double = min(a.toDouble(), b.toDouble())
fun mx(a: Number, b: Number): Double = max(a.toDouble(), b.toDouble())
fun cl(x: Double, a: Double, b: Double): Double = max(a, min(b, x))
val MAIN = Handler(Looper.getMainLooper())
fun onMain(f: () -> Unit) { MAIN.post(f) }
fun after(s: Double, f: () -> Unit) { MAIN.postDelayed(f, (s * 1000).toLong()) }

data class Fr(val x: Double, val y: Double, val w: Double, val h: Double) {
  val maxX get() = x + w
  val maxY get() = y + h
  fun inset(dx: Double, dy: Double) = Fr(x + dx, y + dy, w - 2 * dx, h - 2 * dy)
  companion object { val zero = Fr(0.0, 0.0, 0.0, 0.0) }
}
fun F(x: Number, y: Number, w: Number, h: Number) = Fr(x.toDouble(), y.toDouble(), w.toDouble(), h.toDouble())
data class Tf(val tx: Double = 0.0, val ty: Double = 0.0, val sx: Double = 1.0, val sy: Double = 1.0, val rot: Double = 0.0) {
  companion object {
    val identity = Tf()
    fun t(x: Number, y: Number) = Tf(tx = x.toDouble(), ty = y.toDouble())
    fun s(k: Number) = Tf(sx = k.toDouble(), sy = k.toDouble())
  }
}

// ---------- animation (UIView.animate style) ----------
class SpringInterp(damp: Double) : TimeInterpolator {
  private val z = cl(damp, 0.05, 1.0); private val w = 6.9 / z; private val wd = w * sqrt(max(1e-6, 1 - z * z))
  override fun getInterpolation(t: Float): Float {
    if (t >= 1f) return 1f
    val x = t.toDouble()
    val v = if (z >= 0.999) 1 - exp(-w * x) * (1 + w * x) else 1 - exp(-z * w * x) * (cos(wd * x) + (z * w / wd) * sin(wd * x))
    return v.toFloat()
  }
}
object Curves {
  val easeInOut = TimeInterpolator { t -> (if (t < 0.5f) 2 * t * t else 1 - (-2 * t + 2).pow(2) / 2) }
  val easeOut = TimeInterpolator { t -> 1 - (1 - t) * (1 - t) * (1 - t) }
  val easeIn = TimeInterpolator { t -> t * t * t }
  val linear = TimeInterpolator { t -> t }
}
class AnimSpec(val dur: Double, val delay: Double, val interp: TimeInterpolator, val repeat: Boolean = false)
object Anim {
  var cur: AnimSpec? = null
  fun run(spec: AnimSpec, block: () -> Unit, done: (() -> Unit)?) {
    val prev = cur; cur = spec
    try { block() } finally { cur = prev }
    if (done != null) after(spec.delay + spec.dur) { done() }
  }
}
fun spring(d: Double, damp: Double, delay: Double = 0.0, done: (() -> Unit)? = null, block: () -> Unit) = Anim.run(AnimSpec(d, delay, SpringInterp(damp)), block, done)
fun anim(d: Double, delay: Double = 0.0, curve: TimeInterpolator = Curves.easeInOut, repeat: Boolean = false, done: (() -> Unit)? = null, block: () -> Unit) =
  Anim.run(AnimSpec(d, delay, curve, repeat), block, done)
/// runs without animation even inside an animation block
fun noAnim(block: () -> Unit) { val p = Anim.cur; Anim.cur = null; try { block() } finally { Anim.cur = p } }

// ---------- the base view ----------
@SuppressLint("ViewConstructor")
open class UV(ctx: Context = APP) : ViewGroup(ctx) {
  var tagI = 0
  var ident: String? = null
  var frame: Fr = Fr.zero
    set(v) {
      val sized = v.w != field.w || v.h != field.h
      field = v
      val s = Anim.cur
      if (s != null && pFrame != v && isAttachedToWindow) animFrame(pFrame, v, s) else { stop("frame"); pFrame = v }
      if (sized) needsLayout = true
      requestLayout()
    }
  var pFrame: Fr = Fr.zero; private set
  val bounds: Fr get() = Fr(0.0, 0.0, frame.w, frame.h)
  var needsLayout = true
  private var lastW = -1.0; private var lastH = -1.0
  private val anims = HashMap<String, ValueAnimator>()

  var al: Double = 1.0
    set(v) { field = v; val s = Anim.cur; if (s != null && isAttachedToWindow && abs(alpha - v) > 0.001) animF("alpha", alpha, v.toFloat(), s) { alpha = it } else { stop("alpha"); alpha = v.toFloat() } }
  var tf: Tf = Tf.identity
    set(v) {
      val old = curTf(); field = v
      val s = Anim.cur
      if (s != null && isAttachedToWindow && old != v) {
        animF("tf", 0f, 1f, s) { k -> val t = k.toDouble(); applyTf(Tf(old.tx + (v.tx - old.tx) * t, old.ty + (v.ty - old.ty) * t, old.sx + (v.sx - old.sx) * t, old.sy + (v.sy - old.sy) * t, old.rot + (v.rot - old.rot) * t)) }
      } else { stop("tf"); applyTf(v) }
    }
  private fun curTf() = Tf(translationX / DENS.toDouble(), translationY / DENS.toDouble(), scaleX.toDouble(), scaleY.toDouble(), Math.toRadians(rotation.toDouble()))
  private fun applyTf(t: Tf) { translationX = px(t.tx); translationY = px(t.ty); scaleX = t.sx.toFloat(); scaleY = t.sy.toFloat(); rotation = Math.toDegrees(t.rot).toFloat() }
  var hidden = false
    set(v) { field = v; visibility = if (v) INVISIBLE else VISIBLE }
  var touchable = true

  // background, corners, border, clipping
  var bg: Int? = null; set(v) { field = v; updBg() }
  var corner = 0.0; set(v) { field = v; updBg() }
  var topCornersOnly = false; set(v) { field = v; updBg() }
  var border = 0.0; set(v) { field = v; updBg() }
  var borderColor = Color.TRANSPARENT; set(v) { field = v; updBg() }
  var clips = false; set(v) { field = v; clipChildren = v; updBg() }

  init { clipChildren = false; clipToPadding = false; setWillNotDraw(true) }

  private fun updBg() {
    val r = px(corner); val radii = if (topCornersOnly) floatArrayOf(r, r, r, r, 0f, 0f, 0f, 0f) else floatArrayOf(r, r, r, r, r, r, r, r)
    if (bg == null) background = null
    else { val g = GradientDrawable(); g.setColor(bg ?: Color.TRANSPARENT); g.cornerRadii = radii; background = g }
    // the border is a foreground so it draws over content (like CALayer borders)
    if (border > 0) { val f = GradientDrawable(); f.setColor(Color.TRANSPARENT); f.cornerRadii = radii; f.setStroke(max(1, ipx(border)), borderColor); foreground = f } else foreground = null
    if (corner > 0 && clips) {
      outlineProvider = object : ViewOutlineProvider() {
        override fun getOutline(v: View, o: Outline) { val r = px(corner); if (topCornersOnly) o.setRoundRect(0, 0, v.width, v.height + r.roundToInt(), r) else o.setRoundRect(0, 0, v.width, v.height, r) }
      }
      clipToOutline = true
    } else { clipToOutline = false; outlineProvider = if (background != null) ViewOutlineProvider.BACKGROUND else null }
    invalidateOutline(); invalidate()
  }

  private fun stop(k: String) { anims.remove(k)?.cancel() }
  private fun start(k: String, a: ValueAnimator, s: AnimSpec) {
    stop(k); anims[k] = a
    a.duration = (s.dur * 1000).toLong(); a.startDelay = (s.delay * 1000).toLong(); a.interpolator = s.interp
    if (s.repeat) { a.repeatCount = ValueAnimator.INFINITE; a.repeatMode = ValueAnimator.REVERSE }
    a.start()
  }
  private fun animF(k: String, from: Float, to: Float, s: AnimSpec, apply: (Float) -> Unit) {
    val a = ValueAnimator.ofFloat(from, to); a.addUpdateListener { apply(it.animatedValue as Float) }; start(k, a, s)
  }
  private fun animFrame(from: Fr, to: Fr, s: AnimSpec) {
    val a = ValueAnimator.ofFloat(0f, 1f)
    a.addUpdateListener { val t = (it.animatedValue as Float).toDouble(); pFrame = Fr(from.x + (to.x - from.x) * t, from.y + (to.y - from.y) * t, from.w + (to.w - from.w) * t, from.h + (to.h - from.h) * t); requestLayout() }
    start("frame", a, s)
  }

  // subviews
  val subs: List<UV> get() = (0 until childCount).mapNotNull { getChildAt(it) as? UV }
  fun add(v: UV) { (v.parent as? ViewGroup)?.removeView(v); addView(v) }
  fun insert(v: UV, at: Int) { (v.parent as? ViewGroup)?.removeView(v); addView(v, max(0, min(at, childCount))) }
  fun insertBelow(v: UV, other: UV) { (v.parent as? ViewGroup)?.removeView(v); addView(v, max(0, indexOfChild(other))) }
  fun front(v: UV) { if (v.parent === this) bringChildToFront(v) }
  fun removeFromSuperview() { (parent as? ViewGroup)?.removeView(this) }
  fun clearSubs() { removeAllViews() }
  fun withTag(t: Int): UV? { if (tagI == t) return this; for (c in subs) { val r = c.withTag(t); if (r != null) return r }; return null }
  /// converts a rect in `from`'s coordinates into this view's coordinates
  fun convert(r: Fr, from: UV): Fr {
    val a = IntArray(2); val b = IntArray(2); from.getLocationInWindow(a); getLocationInWindow(b)
    return Fr(r.x + (a[0] - b[0]) / DENS.toDouble(), r.y + (a[1] - b[1]) / DENS.toDouble(), r.w, r.h)
  }

  // layout
  open fun layoutSubviews() {}
  fun setNeedsLayout() { needsLayout = true; requestLayout() }
  fun layoutIfNeeded() { if (needsLayout || frame.w != lastW || frame.h != lastH) runLayout() }
  private fun runLayout() { needsLayout = false; lastW = frame.w; lastH = frame.h; layoutSubviews() }
  override fun onMeasure(ws: Int, hs: Int) {
    val w = MeasureSpec.getSize(ws); val h = MeasureSpec.getSize(hs)
    setMeasuredDimension(w, h)
    if (parent !is UV) { val f = Fr(0.0, 0.0, w / DENS.toDouble(), h / DENS.toDouble()); if (f.w != frame.w || f.h != frame.h) { noAnim { frame = f } } }
    for (i in 0 until childCount) { val c = getChildAt(i); if (c is UV) c.measure(MeasureSpec.makeMeasureSpec(max(0, ipx(c.pFrame.w)), MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(max(0, ipx(c.pFrame.h)), MeasureSpec.EXACTLY)) else c.measure(MeasureSpec.makeMeasureSpec(w, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(h, MeasureSpec.EXACTLY)) }
  }
  override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
    if (needsLayout || frame.w != lastW || frame.h != lastH) runLayout()
    for (i in 0 until childCount) {
      val c = getChildAt(i)
      if (c is UV) {
        val f = c.pFrame; val L = ipx(f.x); val T = ipx(f.y); val Rr = ipx(f.x + f.w); val B = ipx(f.y + f.h)
        if (c.measuredWidth != Rr - L || c.measuredHeight != B - T) c.measure(MeasureSpec.makeMeasureSpec(max(0, Rr - L), MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(max(0, B - T), MeasureSpec.EXACTLY))
        c.layout(L, T, Rr, B)
      } else c.layout(0, 0, r - l, b - t)
    }
  }

  // touches
  var onTap: (() -> Unit)? = null
  var pressStyle = 0 // 0 none, 1 scale (PButton), 2 dim (icon buttons)
  private var downIn = false
  private val slop = ViewConfiguration.get(ctx).scaledTouchSlop
  override fun dispatchTouchEvent(e: MotionEvent): Boolean {
    if (!touchable || hidden || al < 0.01) return false
    return super.dispatchTouchEvent(e)
  }
  private fun press(on: Boolean) {
    when (pressStyle) {
      1 -> anim(0.16, curve = Curves.easeOut) { tf = if (on) Tf.s(0.965) else Tf.identity; alpha = if (on) 0.88f else al.toFloat() }
      2 -> { alpha = if (on) 0.45f else al.toFloat() }
    }
  }
  @SuppressLint("ClickableViewAccessibility")
  override fun onTouchEvent(e: MotionEvent): Boolean {
    if (onTap == null) return false
    when (e.actionMasked) {
      MotionEvent.ACTION_DOWN -> { downIn = true; press(true); return true }
      MotionEvent.ACTION_MOVE -> {
        val m = slop * 3; val inside = e.x >= -m && e.y >= -m && e.x <= width + m && e.y <= height + m
        if (inside != downIn) { downIn = inside; press(inside) }
      }
      MotionEvent.ACTION_UP -> { press(false); if (downIn) { downIn = false; onTap?.invoke() } }
      MotionEvent.ACTION_CANCEL -> { downIn = false; press(false) }
    }
    return true
  }
}

// ---------- label ----------
const val LEFT = 0
const val CENTER = 1
const val RIGHT = 2
open class ULabel : UV() {
  var text = ""; set(v) { field = v; runs = null; invalidate() }
  var runs: List<Pair<String, Int>>? = null; set(v) { field = v; invalidate() }
  var size = 17.0; set(v) { field = v; invalidate() }
  var face: Typeface = Typeface.DEFAULT; set(v) { field = v; invalidate() }
  var color = Color.BLACK; set(v) { field = v; invalidate() }
  var align = LEFT; set(v) { field = v; invalidate() }
  var kern = 0.0; set(v) { field = v; invalidate() }
  var lines = 1; set(v) { field = v; invalidate() }
  var fit = false; set(v) { field = v; invalidate() }
  var minScale = 0.0; set(v) { field = v; invalidate() }
  var variation: String? = null; set(v) { field = v; invalidate() }
  private val tp = TextPaint(Paint.ANTI_ALIAS_FLAG)
  init { setWillNotDraw(false) }
  private fun prep(sz: Double) {
    tp.typeface = face; tp.textSize = px(sz); tp.letterSpacing = kern.toFloat(); tp.color = color
    tp.setFontVariationSettings(variation)
  }
  val fullText: String get() = runs?.joinToString("") { it.first } ?: text
  /// natural single-line width in points
  fun textWidth(): Double { prep(size); return tp.measureText(fullText) / DENS.toDouble() }
  override fun onDraw(c: Canvas) {
    val s = fullText; if (s.isEmpty() || width <= 0) return
    val w = width.toFloat(); val h = height.toFloat()
    if (lines != 1 || s.contains('\n')) {
      prep(size)
      val al = when (align) { CENTER -> Layout.Alignment.ALIGN_CENTER; RIGHT -> Layout.Alignment.ALIGN_OPPOSITE; else -> Layout.Alignment.ALIGN_NORMAL }
      val lay = StaticLayout.Builder.obtain(s, 0, s.length, tp, max(1, width)).setAlignment(al).setIncludePad(false)
        .setMaxLines(if (lines <= 0) Int.MAX_VALUE else lines).setEllipsize(TextUtils.TruncateAt.END).build()
      c.save(); c.translate(0f, max(0f, (h - lay.height) / 2)); lay.draw(c); c.restore(); return
    }
    var sz = size; prep(sz); var tw = tp.measureText(s)
    if (fit && tw > w) { val k = max(minScale, (w / tw).toDouble()); sz = size * k; prep(sz); tw = tp.measureText(s) }
    val fm = tp.fontMetrics; val base = h / 2 - (fm.ascent + fm.descent) / 2
    var str: CharSequence = s
    if (tw > w + 0.5f && runs == null) { str = TextUtils.ellipsize(s, tp, w, TextUtils.TruncateAt.END); tw = tp.measureText(str, 0, str.length) }
    var x = when (align) { CENTER -> (w - tw) / 2; RIGHT -> w - tw; else -> 0f }
    val rs = runs
    if (rs == null) { tp.color = color; c.drawText(str, 0, str.length, x, base, tp) }
    else for ((t, col) in rs) { tp.color = col; c.drawText(t, x, base, tp); x += tp.measureText(t) }
  }
}

// ---------- image ----------
class UImg(bmp: Bitmap? = null) : UV() {
  var bmp: Bitmap? = bmp; set(v) { field = v; invalidate() }
  var fill = false; set(v) { field = v; invalidate() }
  var tint: Int? = null; set(v) { field = v; invalidate() }
  private val p = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
  init { setWillNotDraw(false) }
  override fun onDraw(c: Canvas) {
    val b = bmp ?: return; if (width <= 0 || height <= 0 || b.width <= 0) return
    val sw = width.toFloat() / b.width; val sh = height.toFloat() / b.height; val k = if (fill) max(sw, sh) else min(sw, sh)
    val dw = b.width * k; val dh = b.height * k; val dx = (width - dw) / 2; val dy = (height - dh) / 2
    p.colorFilter = tint?.let { PorterDuffColorFilter(it, PorterDuff.Mode.SRC_IN) }
    c.drawBitmap(b, null, RectF(dx, dy, dx + dw, dy + dh), p)
  }
}

// ---------- scroll view (UIScrollView-like, optional paging) ----------
open class UScroll(var horizontal: Boolean = false) : UV() {
  var paging = false
  var scrollEnabled = true
  var contentW = 0.0
  var contentH = 0.0
  var onScroll: (() -> Unit)? = null
  var passY = 0.0
  private val scroller = OverScroller(APP)
  private var vt: VelocityTracker? = null
  var isDragging = false; private set
  val isDecelerating: Boolean get() = !scroller.isFinished
  private var downX = 0f; private var downY = 0f; private var lastX = 0f; private var lastY = 0f
  private val slop = ViewConfiguration.get(APP).scaledTouchSlop
  private val minFling = ViewConfiguration.get(APP).scaledMinimumFlingVelocity
  init { clips = true }
  val offY: Double get() = scrollY / DENS.toDouble()
  val offX: Double get() = scrollX / DENS.toDouble()
  private fun maxPx(): Int = if (horizontal) max(0, ipx(contentW) - width) else max(0, ipx(contentH) - height)
  fun setOffset(v: Double, animated: Boolean = false) {
    val t = ipx(v); scroller.forceFinished(true)
    if (animated) {
      val cur = if (horizontal) scrollX else scrollY
      if (horizontal) scroller.startScroll(scrollX, 0, t - cur, 0, 320) else scroller.startScroll(0, scrollY, 0, t - cur, 320)
      postInvalidateOnAnimation()
    } else if (horizontal) scrollTo(t, 0) else scrollTo(0, t)
  }
  override fun onScrollChanged(l: Int, t: Int, ol: Int, ot: Int) { super.onScrollChanged(l, t, ol, ot); onScroll?.invoke() }
  override fun computeScroll() { if (scroller.computeScrollOffset()) { scrollTo(scroller.currX, scroller.currY); postInvalidateOnAnimation() } }
  override fun dispatchTouchEvent(e: MotionEvent): Boolean {
    if (e.actionMasked == MotionEvent.ACTION_DOWN && passY > 0 && e.y / DENS >= passY) return false
    return super.dispatchTouchEvent(e)
  }
  private fun track(e: MotionEvent) { if (vt == null) vt = VelocityTracker.obtain(); vt?.addMovement(e) }
  private fun wantsDrag(e: MotionEvent): Boolean {
    if (!scrollEnabled || maxPx() <= 0) return false
    val dx = e.x - downX; val dy = e.y - downY; val p = if (horizontal) dx else dy; val o = if (horizontal) dy else dx
    return abs(p) > slop && abs(p) > abs(o)
  }
  private val samples = ArrayDeque<Pair<Long, Float>>()
  private fun sample(e: MotionEvent) { val t = e.eventTime; samples.addLast(t to (if (horizontal) e.x else e.y)); while (samples.size > 2 && t - samples.first().first > 120) samples.removeFirst() }
  /// fallback fling speed (px/s, positive = content moves forward) from the last ~120 ms of finger movement
  private fun manualVelocity(): Float { if (samples.size < 2) return 0f; val a = samples.first(); val b = samples.last(); val dt = (b.first - a.first).coerceAtLeast(1L); return -(b.second - a.second) * 1000f / dt }
  private fun beginDrag(e: MotionEvent) { samples.clear(); sample(e); android.util.Log.d("LDScroll", "beginDrag h=$horizontal"); isDragging = true; lastX = e.x; lastY = e.y; parent?.requestDisallowInterceptTouchEvent(true) }
  override fun onInterceptTouchEvent(e: MotionEvent): Boolean {
    when (e.actionMasked) {
      MotionEvent.ACTION_DOWN -> {
        vt?.recycle(); vt = null; track(e); downX = e.x; downY = e.y; lastX = e.x; lastY = e.y; isDragging = false
        if (!scroller.isFinished && scrollEnabled) { scroller.forceFinished(true); beginDrag(e); return true }
      }
      MotionEvent.ACTION_MOVE -> { track(e); if (!isDragging && wantsDrag(e)) beginDrag(e) }
      MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> { if (!isDragging) { vt?.recycle(); vt = null } }
    }
    return isDragging
  }
  @SuppressLint("ClickableViewAccessibility")
  override fun onTouchEvent(e: MotionEvent): Boolean {
    track(e)
    when (e.actionMasked) {
      MotionEvent.ACTION_DOWN -> { downX = e.x; downY = e.y; lastX = e.x; lastY = e.y; return scrollEnabled }
      MotionEvent.ACTION_MOVE -> {
        if (!isDragging && wantsDrag(e)) beginDrag(e)
        if (isDragging) {
          sample(e)
          val m = maxPx()
          if (horizontal) scrollTo(max(0, min(m, scrollX + (lastX - e.x).roundToInt())), 0) else scrollTo(0, max(0, min(m, scrollY + (lastY - e.y).roundToInt())))
          lastX = e.x; lastY = e.y
        }
      }
      MotionEvent.ACTION_UP -> {
        if (isDragging) {
          sample(e); val t = vt; t?.computeCurrentVelocity(1000); val v1 = -(if (horizontal) t?.xVelocity ?: 0f else t?.yVelocity ?: 0f); val v2 = manualVelocity()
          settle(if (abs(v1) >= abs(v2)) v1 else v2)
        }
        isDragging = false; vt?.recycle(); vt = null
      }
      MotionEvent.ACTION_CANCEL -> { if (isDragging) settle(0f); isDragging = false; vt?.recycle(); vt = null }
    }
    return true
  }
  private fun settle(v: Float) {
    val m = maxPx(); val cur = if (horizontal) scrollX else scrollY
    android.util.Log.d("LDScroll", "settle v=$v cur=$cur max=$m paging=$paging h=$horizontal")
    if (paging) {
      val page = if (horizontal) width else height; if (page <= 0) return
      val pos = cur.toFloat() / page; val base = floor(pos).toInt(); val th = max(minFling * 2f, 350 * DENS)
      var target = when { v > th -> base + 1; v < -th -> base; else -> pos.roundToInt() }
      target = max(0, min((m + page - 1) / page, target))
      val dest = min(m, target * page); val dist = abs(dest - cur)
      val dur = (220 + min(180, dist / max(1, page / 180))).toInt()
      if (horizontal) scroller.startScroll(cur, 0, dest - cur, 0, dur) else scroller.startScroll(0, cur, 0, dest - cur, dur)
    } else {
      if (abs(v) < minFling) return
      if (horizontal) scroller.fling(cur, 0, v.toInt(), 0, 0, m, 0, 0) else scroller.fling(0, cur, 0, v.toInt(), 0, 0, 0, m)
    }
    postInvalidateOnAnimation()
  }
}

// ---------- pan catcher: steals vertical drags from its children (settings card, sheet pull-down) ----------
open class UPan : UV() {
  enum class St { BEGAN, CHANGED, ENDED, CANCELLED }
  var onPan: ((St, Double, Double, Double, Double) -> Unit)? = null // state, tx, ty, vx, vy (points)
  var shouldBegin: ((Double, Double) -> Boolean) = { dx, dy -> abs(dy) > abs(dx) }
  var anyDirection = false
  private var downX = 0f; private var downY = 0f; private var active = false; private var vt: VelocityTracker? = null
  private val slop = ViewConfiguration.get(APP).scaledTouchSlop
  private fun emit(s: St, e: MotionEvent) {
    var vx = 0.0; var vy = 0.0
    vt?.let { it.computeCurrentVelocity(1000); vx = it.xVelocity / DENS.toDouble(); vy = it.yVelocity / DENS.toDouble() }
    onPan?.invoke(s, (e.rawX - downX) / DENS.toDouble(), (e.rawY - downY) / DENS.toDouble(), vx, vy)
  }
  override fun onInterceptTouchEvent(e: MotionEvent): Boolean {
    when (e.actionMasked) {
      MotionEvent.ACTION_DOWN -> { downX = e.rawX; downY = e.rawY; active = false; vt?.recycle(); vt = VelocityTracker.obtain(); vt?.addMovement(e) }
      MotionEvent.ACTION_MOVE -> {
        vt?.addMovement(e); val dx = e.rawX - downX; val dy = e.rawY - downY
        if (!active && hypot(dx, dy) > slop && shouldBegin(dx / DENS.toDouble(), dy / DENS.toDouble())) { active = true; parent?.requestDisallowInterceptTouchEvent(true); emit(St.BEGAN, e) }
      }
    }
    return active
  }
  @SuppressLint("ClickableViewAccessibility")
  override fun onTouchEvent(e: MotionEvent): Boolean {
    vt?.addMovement(e)
    when (e.actionMasked) {
      MotionEvent.ACTION_DOWN -> { if (onTap != null) return super.onTouchEvent(e); downX = e.rawX; downY = e.rawY; return anyDirection }
      MotionEvent.ACTION_MOVE -> {
        if (!active) { val dx = e.rawX - downX; val dy = e.rawY - downY; if (hypot(dx, dy) > slop && shouldBegin(dx / DENS.toDouble(), dy / DENS.toDouble())) { active = true; parent?.requestDisallowInterceptTouchEvent(true); emit(St.BEGAN, e) } }
        if (active) emit(St.CHANGED, e)
      }
      MotionEvent.ACTION_UP -> { if (active) emit(St.ENDED, e) else if (onTap != null) return super.onTouchEvent(e); active = false }
      MotionEvent.ACTION_CANCEL -> { if (active) emit(St.CANCELLED, e); active = false; if (onTap != null) return super.onTouchEvent(e) }
    }
    return true
  }
}
