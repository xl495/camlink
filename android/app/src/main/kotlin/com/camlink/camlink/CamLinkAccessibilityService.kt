package com.camlink.camlink

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.Context
import android.graphics.Path
import android.os.Build
import android.util.DisplayMetrics
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent

/**
 * Dual-purpose AccessibilityService for Android-to-Android Native Camera Casting:
 * 1. Real-time foreground package tracking (`TYPE_WINDOW_STATE_CHANGED`) so the
 *    App Whitelist Privacy Shield immediately pauses screen casting & blocks
 *    remote taps whenever the Host switches away from whitelisted camera apps.
 * 2. Smooth remote finger tap (`performTap`) and swipe (`performSwipe`) gesture
 *    injection so the Viewer can operate ANY button or focus point inside the
 *    Host phone's native OEM Camera app.
 */
class CamLinkAccessibilityService : AccessibilityService() {

    companion object {
        @Volatile
        var instance: CamLinkAccessibilityService? = null

        @Volatile
        var currentForegroundPackage: String = ""

        @Volatile
        var onForegroundAppChanged: ((String) -> Unit)? = null

        fun isEnabled(): Boolean = instance != null
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null) return
        if (event.eventType == AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) {
            val pkg = event.packageName?.toString() ?: return
            if (pkg.isBlank()) return

            // Ignore system input methods or transient Android system dialogs if empty;
            // DO track systemui/launcher/messaging apps so privacy shield triggers immediately!
            if (pkg != currentForegroundPackage) {
                currentForegroundPackage = pkg
                onForegroundAppChanged?.invoke(pkg)
            }
        }
    }

    override fun onInterrupt() {
        // No-op
    }

    override fun onUnbind(intent: android.content.Intent?): Boolean {
        instance = null
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        instance = null
        super.onDestroy()
    }

    fun performNormalizedTap(normX: Float, normY: Float): Boolean {
        val (screenW, screenH) = getRealScreenSize()
        if (screenW <= 0 || screenH <= 0) return false

        val x = (normX.coerceIn(0.01f, 0.99f) * screenW)
        val y = (normY.coerceIn(0.01f, 0.99f) * screenH)

        val path = Path().apply { moveTo(x, y) }
        val stroke = GestureDescription.StrokeDescription(path, 0L, 48L)
        val gesture = GestureDescription.Builder().addStroke(stroke).build()
        return dispatchGesture(gesture, null, null)
    }

    fun performNormalizedSwipe(
        nx1: Float,
        ny1: Float,
        nx2: Float,
        ny2: Float,
        durationMs: Long
    ): Boolean {
        val (screenW, screenH) = getRealScreenSize()
        if (screenW <= 0 || screenH <= 0) return false

        val x1 = nx1.coerceIn(0.01f, 0.99f) * screenW
        val y1 = ny1.coerceIn(0.01f, 0.99f) * screenH
        val x2 = nx2.coerceIn(0.01f, 0.99f) * screenW
        val y2 = ny2.coerceIn(0.01f, 0.99f) * screenH

        val path = Path().apply {
            moveTo(x1, y1)
            lineTo(x2, y2)
        }
        val stroke = GestureDescription.StrokeDescription(
            path,
            0L,
            durationMs.coerceIn(80L, 1200L)
        )
        val gesture = GestureDescription.Builder().addStroke(stroke).build()
        return dispatchGesture(gesture, null, null)
    }

    private fun getRealScreenSize(): Pair<Int, Int> {
        val wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val bounds = wm.currentWindowMetrics.bounds
            Pair(bounds.width(), bounds.height())
        } else {
            val dm = DisplayMetrics()
            @Suppress("DEPRECATION")
            wm.defaultDisplay.getRealMetrics(dm)
            Pair(dm.widthPixels, dm.heightPixels)
        }
    }
}
