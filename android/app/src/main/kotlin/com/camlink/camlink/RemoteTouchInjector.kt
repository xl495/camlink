package com.camlink.camlink

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.graphics.Path
import android.graphics.PathMeasure
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock

/**
 * Replays the Viewer's fingers on this phone while they are still moving, so
 * sliders, long presses, drags and pinches behave like direct touch.
 *
 * Android only accepts whole gestures, so live touch is a chain of short
 * segments joined with `continueStroke`. The system cancels the chain unless:
 * - a segment starts at exactly the coordinates where the previous one ended;
 * - every finger that is still down takes part in every segment;
 * - a finger joining an ongoing gesture starts later than time 0.
 *
 * Main thread only.
 */
class RemoteTouchInjector(
    private val service: AccessibilityService,
    private val screenSize: () -> Pair<Int, Int>
) {
    companion object {
        const val ACTION_DOWN = 0
        const val ACTION_MOVE = 1
        const val ACTION_UP = 2

        /** Sent while a finger rests, so the watchdog knows the Viewer is alive. */
        const val ACTION_KEEP_ALIVE = 3

        private const val SEGMENT_MS = 24L
        private const val TAP_MS = 50L
        private const val WATCHDOG_MS = 2500L
    }

    private class Finger(
        /** Fingers that were lifting when this one landed (keeps double taps separate). */
        val waitFor: Set<Int>,
        var x: Float,
        var y: Float
    ) {
        val downAt = SystemClock.uptimeMillis()
        val pending = ArrayList<Pair<Float, Float>>()
        var stroke: GestureDescription.StrokeDescription? = null
        var lifted = false
    }

    private val handler = Handler(Looper.getMainLooper())
    private val fingers = LinkedHashMap<Int, Finger>()
    private var segmentInFlight = false

    /** Lifts everything if the Viewer disappears mid-gesture. */
    private val watchdog = Runnable { releaseAll() }

    /** Each event is `[fingerId, action, normalizedX, normalizedY]`. */
    fun handle(events: List<List<Number>>) {
        val (w, h) = screenSize()
        if (w <= 0 || h <= 0) return

        for (e in events) {
            if (e.size < 4) continue
            val id = e[0].toInt()
            val x = e[2].toFloat().coerceIn(0.002f, 0.998f) * w
            val y = e[3].toFloat().coerceIn(0.002f, 0.998f) * h
            when (e[1].toInt()) {
                ACTION_DOWN -> {
                    val lifting = fingers.filterValues { it.lifted }.keys.toSet()
                    fingers[id] = Finger(lifting, x, y)
                }
                ACTION_MOVE -> fingers[id]?.takeIf { !it.lifted }?.pending?.add(Pair(x, y))
                ACTION_UP -> fingers[id]?.takeIf { !it.lifted }?.let {
                    it.pending.add(Pair(x, y))
                    it.lifted = true
                }
            }
        }

        handler.removeCallbacks(watchdog)
        if (fingers.values.any { !it.lifted }) {
            handler.postDelayed(watchdog, WATCHDOG_MS)
        }
        pump()
    }

    fun releaseAll() {
        handler.removeCallbacks(watchdog)
        fingers.entries.removeAll { it.value.stroke == null }
        fingers.values.forEach { it.lifted = true }
        pump()
    }

    private fun reset() {
        handler.removeCallbacks(watchdog)
        fingers.clear()
        segmentInFlight = false
    }

    private fun pathOf(finger: Finger): Path = Path().apply {
        moveTo(finger.x, finger.y)
        if (finger.pending.isEmpty()) {
            lineTo(finger.x, finger.y)
        } else {
            finger.pending.forEach { (px, py) -> lineTo(px, py) }
        }
    }

    private fun pump() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            replayFinishedStrokes()
            return
        }
        if (segmentInFlight) return

        val active = fingers.values.filter { f ->
            f.stroke != null || f.waitFor.none { it in fingers }
        }
        if (active.none { it.stroke == null || it.pending.isNotEmpty() || it.lifted }) return

        val gestureOngoing = active.any { it.stroke != null }
        val duration = if (active.any { it.stroke == null && it.lifted }) TAP_MS else SEGMENT_MS

        try {
            val gesture = GestureDescription.Builder()
            for (f in active) {
                val path = pathOf(f)
                val previous = f.stroke
                val next = when {
                    previous != null -> previous.continueStroke(path, 0L, duration, !f.lifted)
                    gestureOngoing ->
                        GestureDescription.StrokeDescription(path, 1L, duration - 1L, !f.lifted)
                    else -> GestureDescription.StrokeDescription(path, 0L, duration, !f.lifted)
                }
                gesture.addStroke(next)
                f.stroke = next

                // Measure the end point the way the framework does: a rounding
                // difference in the next start point would cancel the gesture.
                val measure = PathMeasure(path, false)
                if (measure.length > 0f) {
                    val end = FloatArray(2)
                    if (measure.getPosTan(measure.length, end, null)) {
                        f.x = end[0]
                        f.y = end[1]
                    }
                }
                f.pending.clear()
            }

            val finishing = fingers.filterValues { it.lifted && it in active }.keys.toSet()
            segmentInFlight = true
            val accepted = service.dispatchGesture(
                gesture.build(),
                object : AccessibilityService.GestureResultCallback() {
                    override fun onCompleted(description: GestureDescription?) {
                        segmentInFlight = false
                        fingers.keys.removeAll(finishing)
                        pump()
                    }

                    override fun onCancelled(description: GestureDescription?) {
                        // Usually the camera holder touched the screen: they win.
                        reset()
                    }
                },
                handler
            )
            if (!accepted) reset()
        } catch (_: IllegalArgumentException) {
            reset()
        } catch (_: IllegalStateException) {
            reset()
        }
    }

    /** Android 7 cannot continue strokes: replay each one when its finger lifts. */
    private fun replayFinishedStrokes() {
        val finished = fingers.values.filter { it.lifted }
        if (finished.isEmpty() || finished.size != fingers.size) return
        try {
            val gesture = GestureDescription.Builder()
            for (f in finished) {
                val held = (SystemClock.uptimeMillis() - f.downAt).coerceIn(TAP_MS, 10_000L)
                gesture.addStroke(GestureDescription.StrokeDescription(pathOf(f), 0L, held))
            }
            service.dispatchGesture(gesture.build(), null, null)
        } catch (_: IllegalArgumentException) {
        }
        fingers.clear()
    }
}
