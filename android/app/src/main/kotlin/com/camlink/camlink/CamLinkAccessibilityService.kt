package com.camlink.camlink

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Path
import android.graphics.Rect
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.DisplayMetrics
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityWindowInfo

/**
 * Dual-purpose AccessibilityService for Android-to-Android Native Camera Casting:
 * 1. Real-time tracking of the apps visible on screen so the
 *    App Whitelist Privacy Shield immediately pauses screen casting & blocks
 *    remote taps whenever the Host switches away from whitelisted camera apps.
 * 2. Live multi-finger remote touch ([RemoteTouchInjector]) plus one-shot taps and
 *    swipes, so the Viewer can operate whatever the Host is sharing.
 */
class CamLinkAccessibilityService : AccessibilityService() {

    companion object {
        @Volatile
        var instance: CamLinkAccessibilityService? = null

        @Volatile
        var currentForegroundPackage: String = ""

        /** Every app the user can currently see, including split screen and pop-up windows. */
        @Volatile
        var visiblePackages: Set<String> = emptySet()

        @Volatile
        var onForegroundAppChanged: ((String) -> Unit)? = null

        @Volatile
        var onEnabledChanged: ((Boolean) -> Unit)? = null

        const val SYSTEM_UI = "com.android.systemui"

        fun isEnabled(): Boolean = instance != null
    }

    private val handler = Handler(Looper.getMainLooper())
    private val recheck = Runnable { refreshForeground(null) }

    val touchInjector by lazy { RemoteTouchInjector(this) { getRealScreenSize() } }

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
        refreshForeground(null)
        handler.postDelayed(recheck, 350L)
        onEnabledChanged?.invoke(true)
        onForegroundAppChanged?.invoke(currentForegroundPackage)
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null) return
        val eventPackage = when (event.eventType) {
            AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED -> event.packageName?.toString()
            AccessibilityEvent.TYPE_WINDOWS_CHANGED -> null
            else -> return
        }
        refreshForeground(eventPackage)
        // Window lists are briefly wrong during transitions; look again once settled.
        handler.removeCallbacks(recheck)
        handler.postDelayed(recheck, 350L)
    }

    /**
     * Reads the real window list instead of trusting the last event, so closing
     * the notification shade or the volume panel restores the camera, while an
     * expanded shade still counts as private content.
     */
    private fun refreshForeground(eventPackage: String?) {
        val (screenW, screenH) = getRealScreenSize()
        val seen = LinkedHashSet<String>()
        var primary: String? = null
        var primaryIsActive = false
        val bounds = Rect()

        val currentWindows = try {
            windows
        } catch (_: Exception) {
            emptyList<AccessibilityWindowInfo>()
        }
        for (window in currentWindows) {
            val pkg = window.root?.packageName?.toString()
            when (window.type) {
                AccessibilityWindowInfo.TYPE_APPLICATION -> {
                    if (pkg.isNullOrBlank()) continue
                    seen.add(pkg)
                    if (primary == null || (window.isActive && !primaryIsActive)) {
                        primary = pkg
                        primaryIsActive = window.isActive
                    }
                }
                AccessibilityWindowInfo.TYPE_SYSTEM -> {
                    window.getBoundsInScreen(bounds)
                    if (window.isFocused &&
                        bounds.width() >= screenW / 2 &&
                        bounds.height() >= screenH / 2
                    ) {
                        seen.add(pkg ?: SYSTEM_UI)
                    }
                }
            }
        }

        if (primary == null) {
            primary = eventPackage?.takeIf { it.isNotBlank() } ?: currentForegroundPackage
            if (primary.isNotBlank()) seen.add(primary)
        }
        // Some launchers keep a window listed underneath the app in front.
        val launcher = homePackage
        if (launcher != null && primary != launcher) seen.remove(launcher)

        if (primary != currentForegroundPackage || seen != visiblePackages) {
            currentForegroundPackage = primary
            visiblePackages = seen
            onForegroundAppChanged?.invoke(primary)
        }
    }

    private val homePackage: String? by lazy {
        packageManager.resolveActivity(
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME),
            PackageManager.MATCH_DEFAULT_ONLY
        )?.activityInfo?.packageName
    }

    private fun handleDisconnected() {
        if (instance == null) return
        instance = null
        handler.removeCallbacks(recheck)
        visiblePackages = emptySet()
        currentForegroundPackage = ""
        onEnabledChanged?.invoke(false)
    }

    override fun onInterrupt() {
        // No-op
    }

    override fun onUnbind(intent: android.content.Intent?): Boolean {
        handleDisconnected()
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        handleDisconnected()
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
            val bounds = wm.maximumWindowMetrics.bounds
            Pair(bounds.width(), bounds.height())
        } else {
            val dm = DisplayMetrics()
            @Suppress("DEPRECATION")
            wm.defaultDisplay.getRealMetrics(dm)
            Pair(dm.widthPixels, dm.heightPixels)
        }
    }
}
