package io.github.philpav.fallbackbatterygauge

import android.app.Notification
import android.app.NotificationChannel
import android.app.LocaleManager
import android.app.NotificationManager
import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.drawable.Icon
import android.text.format.DateFormat
import android.util.TypedValue
import java.util.Date

/** Posts the status and warning notifications with the estimate drawn as the status bar icon. */
object Notifier {
    // Importance DEFAULT without sound: Android hides the status bar icons of silent (LOW)
    // notifications when "hide silent notifications in status bar" is on (Battery Guru does the same).
    // A channel's importance cannot be raised by the app, hence the new ID; "status" (LOW, v5 pre-release) is removed.
    private const val STATUS_CHANNEL = "status_v2"
    private const val LEGACY_STATUS_CHANNEL = "status"
    private const val WARN_CHANNEL = "warnings"

    // One notification for status and warning: with two, Android 17 auto-groups them and shows the
    // app icon instead of the number (found 2026-11-30). A warning briefly takes over ID 1 with sound.
    private const val ID = 1
    private const val OLD_WARN_ID = 2 // v5

    fun show(appContext: Context, update: Update) {
        val nm = appContext.getSystemService(NotificationManager::class.java)
        if (update is Update.Cancel) {
            cancelAll(appContext)
            return
        }
        val context = localized(appContext)
        ensureChannels(context, nm)
        val (channel, title, text) = render(context, update)
        val builder = Notification.Builder(context, channel)
            .setSmallIcon(numberIcon(context, iconText(update)))
            .setContentTitle(title)
            .setContentText(text)
            .setCategory(Notification.CATEGORY_STATUS)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setShowWhen(false)
            .setOngoing(true)
            .setTimeoutAfter(STATUS_TIMEOUT_MS)
        // The status never alerts; a warning alerts on every post (sound from the "warnings" channel), and it can be expanded: what to
        // do does not always fit on one line.
        if (channel == STATUS_CHANNEL) builder.setOnlyAlertOnce(true) else builder.setStyle(Notification.BigTextStyle().bigText(text))
        nm.cancel(OLD_WARN_ID)
        nm.notify(ID, builder.build())
    }

    fun cancelAll(context: Context) {
        val nm = context.getSystemService(NotificationManager::class.java)
        nm.cancel(ID)
        nm.cancel(OLD_WARN_ID)
    }

    /**
     * The app's own language (set via the language page), applied explicitly: the update arrives in a
     * receiver of an app without a running activity, possibly before the first unlock. The tile uses it, too.
     */
    fun localized(ctx: Context): Context {
        val locale = appLocaleOrNull {
            val list = ctx.getSystemService(LocaleManager::class.java).applicationLocales
            (0 until list.size()).map { list[it] }
        } ?: return ctx
        val config = Configuration(ctx.resources.configuration).apply { setLocale(locale) }
        return ctx.createConfigurationContext(config)
    }

    /** Channel, title and text for one update, in the app's language. */
    private fun render(ctx: Context, u: Update): Triple<String, String, String> {
        val time = DateFormat.getTimeFormat(ctx).format(Date())
        val sep = ctx.getString(R.string.decimal_separator)
        fun volt(mv: Int) = formatVolt(mv, sep)
        return when (u) {
            is Update.Status ->
                if (u.failed) {
                    Triple(STATUS_CHANNEL, ctx.getString(R.string.failed_title), ctx.getString(R.string.failed_text, time))
                } else {
                    val verdict = ctx.getString(
                        when (verdict(u.pct)) {
                            Verdict.NO_NEED -> R.string.verdict_no_need
                            Verdict.SOON -> R.string.verdict_soon
                            Verdict.NOW -> R.string.verdict_now
                        },
                    )
                    val stage = when (u.stage) {
                        Stage.OFF -> ""
                        Stage.ON -> " · " + ctx.getString(R.string.stage_saver)
                        Stage.EXTREME -> " · " + ctx.getString(R.string.stage_extreme)
                    }
                    Triple(
                        STATUS_CHANNEL,
                        ctx.getString(R.string.status_title, u.pct, verdict),
                        ctx.getString(R.string.status_text, volt(u.mv), ctx.getString(u.cableText()), time) + stage,
                    )
                }
            is Update.Warn -> when (u.reason) {
                Reason.LOW -> Triple(
                    WARN_CHANNEL,
                    ctx.getString(R.string.warn_low_title, u.pct),
                    ctx.getString(R.string.warn_low_text, volt(u.mv), time),
                )
                Reason.EMPTY -> Triple(
                    WARN_CHANNEL,
                    ctx.getString(R.string.warn_empty_title),
                    ctx.getString(R.string.warn_empty_text, volt(u.mv), time),
                )
                Reason.EMPTY_WEAK -> Triple(
                    WARN_CHANNEL,
                    ctx.getString(R.string.warn_empty_weak_title),
                    ctx.getString(R.string.warn_empty_weak_text, volt(u.mv), time),
                )
                Reason.EMPTY_NOSHUTDOWN -> Triple(
                    WARN_CHANNEL,
                    ctx.getString(R.string.warn_empty_noshutdown_title),
                    ctx.getString(R.string.warn_empty_noshutdown_text, volt(u.mv), time),
                )
                // v11: at a fast charger, re-plugging the cable does not help
                Reason.NO_INPUT -> if (u.charger == Charger.TROUBLE) {
                    Triple(
                        WARN_CHANNEL,
                        ctx.getString(R.string.warn_fast_title),
                        ctx.getString(if (u.gentleOff) R.string.warn_fast_off_text else R.string.warn_fast_text, volt(u.mv), time),
                    )
                } else {
                    Triple(
                        WARN_CHANNEL,
                        ctx.getString(R.string.warn_no_input_title),
                        ctx.getString(R.string.warn_no_input_text, volt(u.mv), time),
                    )
                }
            }
            is Update.Notice -> when (u.reason) {
                NoticeReason.LIMIT_UNSUPPORTED -> Triple(
                    WARN_CHANNEL,
                    ctx.getString(R.string.notice_limit_unsupported_title),
                    ctx.getString(R.string.notice_limit_unsupported_text, time),
                )
                NoticeReason.LIMIT_FAILED -> Triple(
                    WARN_CHANNEL,
                    ctx.getString(R.string.notice_limit_failed_title),
                    ctx.getString(R.string.notice_limit_failed_text, time),
                )
                NoticeReason.EXTREME_APP_MISSING -> Triple(
                    WARN_CHANNEL,
                    ctx.getString(R.string.notice_extreme_app_missing_title),
                    ctx.getString(R.string.notice_extreme_app_missing_text, time),
                )
            }
            is Update.Legacy -> Triple(if (u.warn) WARN_CHANNEL else STATUS_CHANNEL, u.title, u.text)
            Update.Cancel -> error("cancel has no content")
        }
    }

    /** Idempotent: creating an existing channel only updates its name (so it follows the language). */
    private fun ensureChannels(ctx: Context, nm: NotificationManager) {
        nm.deleteNotificationChannel(LEGACY_STATUS_CHANNEL)
        nm.createNotificationChannel(
            NotificationChannel(STATUS_CHANNEL, ctx.getString(R.string.channel_status), NotificationManager.IMPORTANCE_DEFAULT).apply {
                setSound(null, null)
                enableVibration(false)
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            },
        )
        nm.createNotificationChannel(
            NotificationChannel(WARN_CHANNEL, ctx.getString(R.string.channel_warnings), NotificationManager.IMPORTANCE_HIGH).apply {
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            },
        )
    }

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
