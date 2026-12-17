package com.dars.my_tutor_app

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build

/**
 * Batch 4 (6.2, 12.1): lesson alarms the phone rings by itself, even with no internet, and the louder ring for a
 * nudge or a lesson that starts now. The app plans the alarms (lib/services/local_alarms.dart) each time it
 * opens and after a booking; the phone keeps them until they ring or the app plans again. Sounds are the phone's
 * own alarm, ringtone or notification sound (nothing downloaded). After a restart of the phone the alarms come
 * back the next time Dars opens.
 */
object LessonAlarm {
    private const val KEYS = "alarm_keys"           // "lessonId|kind" of each planned alarm (push skips these)
    private const val CODES = "alarm_codes"         // request codes, to cancel them
    private val SOUNDS = listOf("alarm", "ringtone", "notification")

    private fun channelId(sound: String) = "dars_alert_" + (if (sound in SOUNDS) sound else "alarm") + "_v1"

    private fun soundUri(sound: String) = when (sound) {
        "ringtone" -> RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
        "notification" -> RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
        else -> RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
    }

    private fun ensureChannel(c: Context, sound: String) {
        if (Build.VERSION.SDK_INT < 26) return
        val id = channelId(sound)
        val m = DarsNotify.manager(c)
        if (m.getNotificationChannel(id) != null) return
        val ch = NotificationChannel(id, "Lesson alarms (" + sound + ")", NotificationManager.IMPORTANCE_HIGH)
        ch.description = "Alarms before a lesson, the ring when it starts, and nudges"
        ch.setSound(
            soundUri(sound),
            AudioAttributes.Builder()
                .setUsage(if (sound == "alarm") AudioAttributes.USAGE_ALARM else AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build(),
        )
        ch.enableVibration(true)
        ch.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        m.createNotificationChannel(ch)
    }

    fun reminderId(lessonId: String, kind: String) = 30000 + (lessonId + kind).hashCode().and(0xffff)

    /**
     * Session 2 (I.6): the Join button of "your lesson starts now". It opens Dars straight into the lesson
     * (MainActivity passes dars_open=join_lesson and the lesson id to the app). Its own request code, so it does
     * not replace the tap on the notification itself.
     */
    @Suppress("DEPRECATION")
    private fun addJoin(c: Context, b: Notification.Builder, id: Int, lessonId: String, joinLabel: String) {
        if (lessonId.isEmpty() || joinLabel.isEmpty()) return
        b.addAction(
            android.R.drawable.sym_action_call, joinLabel,
            DarsNotify.openApp(c, id xor 0x100000, false, mapOf("dars_open" to "join_lesson", "lesson_id" to lessonId)),
        )
    }

    /** Shows the alarm now: the sound repeats until it is seen (at most a minute). */
    @Suppress("DEPRECATION")
    fun alert(c: Context, id: Int, title: String, body: String, sound: String, open: String, lessonId: String = "", joinLabel: String = "") {
        DarsNotify.createChannels(c)
        ensureChannel(c, sound)
        val b = DarsNotify.builder(c, channelId(sound))
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setPriority(Notification.PRIORITY_MAX)
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setContentIntent(DarsNotify.openApp(c, id, false, mapOf("dars_open" to open)))
            .setAutoCancel(true)
        addJoin(c, b, id, lessonId, joinLabel)
        if (Build.VERSION.SDK_INT >= 26) b.setTimeoutAfter(10 * 60_000L)
        if (Build.VERSION.SDK_INT < 26) {
            b.setSound(soundUri(sound))
            b.setDefaults(Notification.DEFAULT_VIBRATE)
        }
        val n = b.build()
        n.flags = n.flags or Notification.FLAG_INSISTENT
        DarsNotify.manager(c).notify(id, n)
        // Insistent sound stops when the card is opened or swiped; stop it anyway after a minute.
        android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
            try {
                val again = DarsNotify.builder(c, channelId(sound))
                    .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
                    .setContentTitle(title)
                    .setContentText(body)
                    .setStyle(Notification.BigTextStyle().bigText(body))
                    .setContentIntent(DarsNotify.openApp(c, id, false, mapOf("dars_open" to open)))
                    .setOnlyAlertOnce(true)
                    .setAutoCancel(true)
                addJoin(c, again, id, lessonId, joinLabel)
                if (DarsNotify.manager(c).activeNotifications.any { it.id == id }) DarsNotify.manager(c).notify(id, again.build())
            } catch (e: Exception) {
            }
        }, 60_000L)
    }

    private fun pending(c: Context, code: Int, extras: Map<String, String>?): PendingIntent? {
        val i = Intent(c, LessonAlarmReceiver::class.java).setAction("dars.alarm.$code")
        extras?.forEach { (k, v) -> i.putExtra(k, v) }
        var f = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= 23) f = f or PendingIntent.FLAG_IMMUTABLE
        if (extras == null) f = (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0) or PendingIntent.FLAG_NO_CREATE
        return PendingIntent.getBroadcast(c, code, i, f)
    }

    fun cancelAll(c: Context) {
        val p = DarsNotify.prefs(c)
        val am = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        for (s in (p.getString(CODES, "") ?: "").split(",")) {
            val code = s.toIntOrNull() ?: continue
            pending(c, code, null)?.let { am.cancel(it); it.cancel() }
        }
        p.edit().putString(CODES, "").putString(KEYS, "").apply()
    }

    /** Replaces every planned alarm with [alarms]: maps of at (ms), lesson_id, kind, title, body. */
    fun schedule(c: Context, alarms: List<Map<String, Any?>>, sound: String): Int {
        cancelAll(c)
        val am = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val now = System.currentTimeMillis()
        val codes = mutableListOf<String>()
        val keys = mutableListOf<String>()
        for (a in alarms.take(40)) {
            val at = (a["at"] as? Number)?.toLong() ?: continue
            if (at <= now) continue
            val lesson = a["lesson_id"]?.toString() ?: continue
            val kind = a["kind"]?.toString() ?: continue
            val code = reminderId(lesson, kind)
            val pi = pending(c, code, mapOf(
                "id" to code.toString(), "title" to (a["title"]?.toString() ?: "Dars"),
                "body" to (a["body"]?.toString() ?: ""),
                // Session 1 (6): the start ring has its own sound (the ring sound); reminders use [sound].
                "sound" to (a["sound"]?.toString()?.takeIf { it.isNotEmpty() } ?: sound),
                // Session 2 (I.6): the lesson, and the Join button's label (only the start ring has one)
                "lesson_id" to lesson,
                "join" to (a["join"]?.toString() ?: ""),
            )) ?: continue
            try {
                if (Build.VERSION.SDK_INT >= 31 && !am.canScheduleExactAlarms()) {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
                } else if (Build.VERSION.SDK_INT >= 23) {
                    am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
                } else {
                    am.setExact(AlarmManager.RTC_WAKEUP, at, pi)
                }
                codes.add(code.toString())
                keys.add("$lesson|$kind")
            } catch (e: Exception) {
            }
        }
        DarsNotify.prefs(c).edit().putString(CODES, codes.joinToString(",")).putString(KEYS, keys.joinToString(",")).apply()
        return codes.size
    }

    /** A reminder push for a lesson and time this phone already rings for by itself is not shown twice. */
    fun planned(c: Context, lessonId: String, kind: String): Boolean =
        (DarsNotify.prefs(c).getString(KEYS, "") ?: "").split(",").contains("$lessonId|$kind")

    fun setRingSound(c: Context, sound: String) {
        DarsNotify.prefs(c).edit().putString("ring_sound", sound).apply()
    }

    fun ringSound(c: Context): String = DarsNotify.prefs(c).getString("ring_sound", "ringtone") ?: "ringtone"
}

class LessonAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        if (DarsNotify.signedOut(c)) return
        val id = i.getStringExtra("id")?.toIntOrNull() ?: return
        LessonAlarm.alert(
            c, id, i.getStringExtra("title") ?: "Dars", i.getStringExtra("body") ?: "",
            i.getStringExtra("sound") ?: "alarm", "lessons",
            i.getStringExtra("lesson_id") ?: "", i.getStringExtra("join") ?: "",
        )
    }
}
