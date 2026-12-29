package com.camlink.camlink

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.RectF
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin

data class OverlayStrokeData(
    val points: List<Pair<Float, Float>>,
    val color: Int,
    val isRectBox: Boolean,
    val label: String?
)

/**
 * Click-through (`FLAG_NOT_TOUCHABLE`) floating overlay drawn directly on top
 * of the Host phone's native OEM Camera app.
 *
 * Displays:
 * - Viewer's synchronized green pose target box & yellow guide arrows
 * - Optional rule-of-thirds composition grid
 * - Prominent direction nudge capsule with gentle vibration
 * - Pocket-hide countdown digits (`3, 2, 1`)
 * - Remote touch ripple ring so the camera holder sees where Viewer tapped
 * - Compact casting / privacy-shield status pill
 */
class OverlayManager(private val context: Context) {

    private val mainHandler = Handler(Looper.getMainLooper())
    private val windowManager =
        context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private var overlayView: CamLinkOverlayView? = null
    private var nudgeClearRunnable: Runnable? = null
    private var tapClearRunnable: Runnable? = null

    fun canDrawOverlays(): Boolean {
        return Settings.canDrawOverlays(context)
    }

    fun show() {
        mainHandler.post {
            if (!canDrawOverlays() || overlayView != null) return@post

            val view = CamLinkOverlayView(context)
            val layoutType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            } else {
                @Suppress("DEPRECATION")
                WindowManager.LayoutParams.TYPE_PHONE
            }

            val params = WindowManager.LayoutParams(
                WindowManager.LayoutParams.MATCH_PARENT,
                WindowManager.LayoutParams.MATCH_PARENT,
                layoutType,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                    WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                    WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                    WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
                PixelFormat.TRANSLUCENT
            ).apply {
                gravity = Gravity.TOP or Gravity.START
            }

            try {
                windowManager.addView(view, params)
                overlayView = view
            } catch (_: Exception) {
                overlayView = null
            }
        }
    }

    fun hide() {
        mainHandler.post {
            nudgeClearRunnable?.let { mainHandler.removeCallbacks(it) }
            tapClearRunnable?.let { mainHandler.removeCallbacks(it) }
            overlayView?.let { view ->
                try {
                    windowManager.removeView(view)
                } catch (_: Exception) {
                }
            }
            overlayView = null
        }
    }

    fun updateStatus(isPrivacyPaused: Boolean, viewerCount: Int) {
        mainHandler.post {
            overlayView?.apply {
                this.isPrivacyPaused = isPrivacyPaused
                this.viewerCount = viewerCount
                invalidate()
            }
        }
    }

    fun setCleanWebcamMode(clean: Boolean) {
        mainHandler.post {
            overlayView?.apply {
                this.cleanWebcamMode = clean
                invalidate()
            }
        }
    }

    fun updateStrokes(showGrid: Boolean, strokes: List<OverlayStrokeData>) {
        mainHandler.post {
            overlayView?.apply {
                this.showGrid = showGrid
                this.strokes = strokes
                invalidate()
            }
        }
    }

    fun showNudge(text: String) {
        vibrateBriefly(45L)
        mainHandler.post {
            nudgeClearRunnable?.let { mainHandler.removeCallbacks(it) }
            overlayView?.apply {
                nudgeText = text
                invalidate()
            }
            val clearTask = Runnable {
                overlayView?.apply {
                    nudgeText = null
                    invalidate()
                }
            }
            nudgeClearRunnable = clearTask
            mainHandler.postDelayed(clearTask, 4000L)
        }
    }

    fun updateCountdown(remainingSec: Int) {
        if (remainingSec > 0) {
            vibrateBriefly(25L)
        }
        mainHandler.post {
            overlayView?.apply {
                countdownSec = remainingSec
                invalidate()
            }
        }
    }

    fun showRemoteTapFeedback(normX: Float, normY: Float) {
        mainHandler.post {
            tapClearRunnable?.let { mainHandler.removeCallbacks(it) }
            overlayView?.apply {
                remoteTapPoint = Pair(normX, normY)
                invalidate()
            }
            val clearTask = Runnable {
                overlayView?.apply {
                    remoteTapPoint = null
                    invalidate()
                }
            }
            tapClearRunnable = clearTask
            mainHandler.postDelayed(clearTask, 900L)
        }
    }

    private fun vibrateBriefly(ms: Long) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager
                vm.defaultVibrator.vibrate(
                    VibrationEffect.createOneShot(ms, VibrationEffect.DEFAULT_AMPLITUDE)
                )
            } else {
                @Suppress("DEPRECATION")
                val v = context.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    v.vibrate(VibrationEffect.createOneShot(ms, VibrationEffect.DEFAULT_AMPLITUDE))
                } else {
                    @Suppress("DEPRECATION")
                    v.vibrate(ms)
                }
            }
        } catch (_: Exception) {
        }
    }

    private class CamLinkOverlayView(context: Context) : View(context) {
        var showGrid: Boolean = false
        var strokes: List<OverlayStrokeData> = emptyList()
        var nudgeText: String? = null
        var countdownSec: Int = 0
        var remoteTapPoint: Pair<Float, Float>? = null
        var isPrivacyPaused: Boolean = false
        var viewerCount: Int = 0
        var cleanWebcamMode: Boolean = false

        private val density = resources.displayMetrics.density

        private val gridPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(72, 255, 255, 255)
            strokeWidth = 1f * density
        }

        private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 3.2f * density
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }

        private val boxFillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
        }

        private val pillBgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
        }

        private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            isFakeBoldText = true
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val w = width.toFloat()
            val h = height.toFloat()
            if (w <= 0f || h <= 0f) return

            // 1. Compact live status pill at top-left (hidden in Clean PC Webcam mode unless privacy paused)
            if (!cleanWebcamMode || isPrivacyPaused) {
                drawStatusPill(canvas)
            }

            // If privacy shield is paused (outside whitelisted camera apps),
            // do not clutter other apps with camera grids or strokes.
            if (isPrivacyPaused) return

            // 2. Optional rule-of-thirds grid
            if (showGrid) {
                canvas.drawLine(w / 3f, 0f, w / 3f, h, gridPaint)
                canvas.drawLine(w * 2f / 3f, 0f, w * 2f / 3f, h, gridPaint)
                canvas.drawLine(0f, h / 3f, w, h / 3f, gridPaint)
                canvas.drawLine(0f, h * 2f / 3f, w, h * 2f / 3f, gridPaint)
            }

            // 3. Synchronized Viewer pose boxes and directional arrows
            for (s in strokes) {
                drawStroke(canvas, w, h, s)
            }

            // 4. Remote tap feedback ring
            remoteTapPoint?.let { (nx, ny) ->
                val cx = nx * w
                val cy = ny * h
                strokePaint.color = Color.parseColor("#FFD60A")
                strokePaint.strokeWidth = 2.4f * density
                canvas.drawCircle(cx, cy, 24f * density, strokePaint)
                boxFillPaint.color = Color.argb(65, 255, 214, 10)
                canvas.drawCircle(cx, cy, 10f * density, boxFillPaint)
            }

            // 5. Floating direction nudge capsule
            nudgeText?.let { label ->
                drawNudgeCapsule(canvas, w, label)
            }

            // 6. Pocket-hide countdown overlay
            if (countdownSec > 0) {
                drawCountdown(canvas, w, h, countdownSec)
            }
        }

        private fun drawStatusPill(canvas: Canvas) {
            val label = if (isPrivacyPaused) {
                "🔒 非白名单已暂停投屏"
            } else {
                "● 投屏中 ($viewerCount)"
            }
            textPaint.textSize = 11.5f * density
            textPaint.color = Color.WHITE
            val textW = textPaint.measureText(label)
            val padH = 10f * density
            val top = 42f * density
            val left = 14f * density
            val rect = RectF(left, top, left + textW + padH * 2, top + 26f * density)

            pillBgPaint.color = if (isPrivacyPaused) {
                Color.argb(215, 220, 53, 69)
            } else {
                Color.argb(185, 20, 24, 33)
            }
            canvas.drawRoundRect(rect, 13f * density, 13f * density, pillBgPaint)
            canvas.drawText(label, left + padH, top + 17.5f * density, textPaint)
        }

        private fun drawNudgeCapsule(canvas: Canvas, w: Float, label: String) {
            textPaint.textSize = 16.5f * density
            textPaint.color = Color.BLACK
            val textW = textPaint.measureText(label)
            val padH = 20f * density
            val boxW = textW + padH * 2
            val left = (w - boxW) / 2f
            val top = 84f * density
            val rect = RectF(left, top, left + boxW, top + 44f * density)

            pillBgPaint.color = Color.parseColor("#FFD60A")
            canvas.drawRoundRect(rect, 22f * density, 22f * density, pillBgPaint)
            canvas.drawText(label, left + padH, top + 28f * density, textPaint)
        }

        private fun drawCountdown(canvas: Canvas, w: Float, h: Float, sec: Int) {
            textPaint.textSize = 96f * density
            textPaint.color = Color.parseColor("#FFD60A")
            val text = sec.toString()
            val textW = textPaint.measureText(text)
            canvas.drawText(text, (w - textW) / 2f, h * 0.48f, textPaint)
        }

        private fun drawStroke(canvas: Canvas, w: Float, h: Float, s: OverlayStrokeData) {
            if (s.points.isEmpty()) return
            strokePaint.color = s.color
            strokePaint.strokeWidth = 3.2f * density

            if (s.isRectBox && s.points.size >= 2) {
                val p1 = s.points.first()
                val p2 = s.points.last()
                val left = minOf(p1.first, p2.first) * w
                val top = minOf(p1.second, p2.second) * h
                val right = maxOf(p1.first, p2.first) * w
                val bottom = maxOf(p1.second, p2.second) * h
                val rect = RectF(left, top, right, bottom)

                boxFillPaint.color = Color.argb(34, Color.red(s.color), Color.green(s.color), Color.blue(s.color))
                canvas.drawRoundRect(rect, 10f * density, 10f * density, boxFillPaint)
                canvas.drawRoundRect(rect, 10f * density, 10f * density, strokePaint)

                if (!s.label.isNullOrEmpty() && rect.width() > 60f * density) {
                    textPaint.textSize = 11.5f * density
                    val tw = textPaint.measureText(s.label)
                    val tagRect = RectF(
                        rect.left + 6f * density,
                        rect.top + 6f * density,
                        rect.left + tw + 18f * density,
                        rect.top + 26f * density
                    )
                    pillBgPaint.color = s.color
                    canvas.drawRoundRect(tagRect, 6f * density, 6f * density, pillBgPaint)
                    textPaint.color = Color.BLACK
                    canvas.drawText(s.label, tagRect.left + 6f * density, tagRect.top + 14.5f * density, textPaint)
                }
                return
            }

            val path = Path()
            val first = s.points.first()
            path.moveTo(first.first * w, first.second * h)
            for (i in 1 until s.points.size) {
                val pt = s.points[i]
                path.lineTo(pt.first * w, pt.second * h)
            }
            canvas.drawPath(path, strokePaint)

            if (s.points.size >= 3) {
                val tip = s.points.last()
                val prev = s.points[max(0, s.points.size - 4)]
                val tx = tip.first * w
                val ty = tip.second * h
                val px = prev.first * w
                val py = prev.second * h
                val dx = tx - px
                val dy = ty - py
                if (dx * dx + dy * dy > 64f) {
                    val angle = atan2(dy.toDouble(), dx.toDouble())
                    val headLen = 14f * density
                    val headAngle = 0.55
                    val headPath = Path().apply {
                        moveTo(
                            (tx - headLen * cos(angle - headAngle)).toFloat(),
                            (ty - headLen * sin(angle - headAngle)).toFloat()
                        )
                        lineTo(tx, ty)
                        lineTo(
                            (tx - headLen * cos(angle + headAngle)).toFloat(),
                            (ty - headLen * sin(angle + headAngle)).toFloat()
                        )
                    }
                    canvas.drawPath(headPath, strokePaint)
                }
            }
        }
    }
}
