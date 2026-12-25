package cn.renqing.renqing_app

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat

object ReminderScheduler {
    const val CHANNEL_ID = "renqing_reminders"
    const val PREFS = "renqing_reminders"
    const val KEY_IDS = "ids"

    fun ensureChannel(ctx: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "回礼提醒",
                    NotificationManager.IMPORTANCE_HIGH
                )
                ch.description = "人情簿到回礼提醒日期时通知"
                nm.createNotificationChannel(ch)
            }
        }
    }

    fun prefs(ctx: Context) = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun schedule(ctx: Context, id: String, title: String, body: String, millis: Long) {
        ensureChannel(ctx)
        val p = prefs(ctx)
        val ids = (p.getStringSet(KEY_IDS, emptySet()) ?: emptySet()).toMutableSet()
        ids.add(id)
        p.edit()
            .putStringSet(KEY_IDS, ids)
            .putLong("${id}_time", millis)
            .putString("${id}_title", title)
            .putString("${id}_body", body)
            .apply()

        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pi = pending(ctx, id, title, body)
        try {
            when {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && am.canScheduleExactAlarms() -> {
                    am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, millis, pi)
                }
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.M -> {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, millis, pi)
                }
                else -> am.set(AlarmManager.RTC_WAKEUP, millis, pi)
            }
        } catch (_: Exception) {
            try {
                am.set(AlarmManager.RTC_WAKEUP, millis, pi)
            } catch (_: Exception) {
            }
        }
    }

    fun cancel(ctx: Context, id: String) {
        val p = prefs(ctx)
        val ids = (p.getStringSet(KEY_IDS, emptySet()) ?: emptySet()).toMutableSet()
        ids.remove(id)
        p.edit()
            .putStringSet(KEY_IDS, ids)
            .remove("${id}_time")
            .remove("${id}_title")
            .remove("${id}_body")
            .apply()
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        try {
            am.cancel(pending(ctx, id, "", ""))
        } catch (_: Exception) {
        }
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.cancel(id.hashCode())
    }

    fun rescheduleAll(ctx: Context) {
        val p = prefs(ctx)
        val ids = p.getStringSet(KEY_IDS, emptySet()) ?: emptySet()
        val now = System.currentTimeMillis()
        for (id in ids) {
            val t = p.getLong("${id}_time", 0L)
            if (t > now) {
                schedule(
                    ctx,
                    id,
                    p.getString("${id}_title", "人情簿回礼提醒") ?: "人情簿回礼提醒",
                    p.getString("${id}_body", "记得回礼") ?: "记得回礼",
                    t
                )
            }
        }
    }

    private fun pending(ctx: Context, id: String, title: String, body: String): PendingIntent {
        val intent = Intent(ctx, ReminderReceiver::class.java).apply {
            action = "cn.renqing.renqing_app.REMINDER_${id}"
            putExtra("id", id)
            putExtra("title", title)
            putExtra("body", body)
        }
        var flags = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            flags = flags or PendingIntent.FLAG_IMMUTABLE
        }
        return PendingIntent.getBroadcast(ctx, id.hashCode(), intent, flags)
    }
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getStringExtra("id") ?: return
        val title = intent.getStringExtra("title") ?: "人情簿回礼提醒"
        val body = intent.getStringExtra("body") ?: "今天该回礼了"
        ReminderScheduler.ensureChannel(context)
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
        var flags = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            flags = flags or PendingIntent.FLAG_IMMUTABLE
        }
        val contentIntent = launch?.let { PendingIntent.getActivity(context, id.hashCode(), it, flags) }
        val builder = NotificationCompat.Builder(context, ReminderScheduler.CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
        if (contentIntent != null) builder.setContentIntent(contentIntent)
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        try {
            nm.notify(id.hashCode(), builder.build())
        } catch (_: SecurityException) {
        }
    }
}

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED ||
            intent.action == Intent.ACTION_MY_PACKAGE_REPLACED
        ) {
            ReminderScheduler.rescheduleAll(context)
        }
    }
}
