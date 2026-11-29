package io.github.philpav.fallbackbatterygauge

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.drawable.Icon
import android.util.TypedValue

/** Posts the status and warning notifications with the estimate drawn as the status bar icon. */
object Notifier {
    // Importance DEFAULT without sound: Android hides the status bar icons of silent (LOW)
    // notifications when "hide silent notifications in status bar" is on (Battery Guru does the same).
    // A channel's importance cannot be raised by the app, hence the new ID; "status" (LOW, v5 pre-release) is removed.
    private const val STATUS_CHANNEL = "status_v2"
    private const val LEGACY_STATUS_CHANNEL = "status"
    private const val WARN_CHANNEL = "warnings"
    private const val STATUS_ID = 1
    private const val WARN_ID = 2

    fun show(context: Context, update: Update) {
        val nm = context.getSystemService(NotificationManager::class.java)
        ensureChannels(nm)
        when (update.kind) {
            Kind.STATUS -> nm.notify(
                STATUS_ID,
                builder(context, STATUS_CHANNEL, update)
                    .setOngoing(true)
                    .setOnlyAlertOnce(true)
                    .setTimeoutAfter(STATUS_TIMEOUT_MS)
                    .build(),
            )
            Kind.WARN -> nm.notify(
                WARN_ID,
                builder(context, WARN_CHANNEL, update).setTimeoutAfter(WARN_TIMEOUT_MS).build(),
            )
            Kind.CANCEL -> cancelAll(context)
        }
    }

    fun cancelAll(context: Context) {
        val nm = context.getSystemService(NotificationManager::class.java)
        nm.cancel(STATUS_ID)
        nm.cancel(WARN_ID)
    }

    /** Idempotent: creating an existing channel only updates its name. */
    private fun ensureChannels(nm: NotificationManager) {
        nm.deleteNotificationChannel(LEGACY_STATUS_CHANNEL)
        nm.createNotificationChannel(
            NotificationChannel(STATUS_CHANNEL, "Akkustand", NotificationManager.IMPORTANCE_DEFAULT).apply {
                setSound(null, null)
                enableVibration(false)
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            },
        )
        nm.createNotificationChannel(
            NotificationChannel(WARN_CHANNEL, "Warnungen", NotificationManager.IMPORTANCE_HIGH).apply {
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            },
        )
    }

    private fun builder(context: Context, channel: String, update: Update): Notification.Builder =
        Notification.Builder(context, channel)
            .setSmallIcon(numberIcon(context, update.iconText))
            .setContentTitle(update.title)
            .setContentText(update.text)
            .setCategory(Notification.CATEGORY_STATUS)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setShowWhen(false)

    /** White text on a transparent 24 dp square, like every status bar icon. */
    private fun numberIcon(context: Context, text: String): Icon {
        val size = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, 24f, context.resources.displayMetrics)
            .toInt().coerceAtLeast(1)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            typeface = Typeface.DEFAULT_BOLD
            textAlign = Paint.Align.CENTER
            textSize = size * textScale(text)
        }
        val width = paint.measureText(text)
        if (width > size) paint.textSize *= size / width
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val baseline = size / 2f - (paint.descent() + paint.ascent()) / 2f
        Canvas(bitmap).drawText(text, size / 2f, baseline, paint)
        return Icon.createWithBitmap(bitmap)
    }
}
