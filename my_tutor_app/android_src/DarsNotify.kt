package com.dars.my_tutor_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.RingtoneManager
import android.os.Build
import org.json.JSONArray

/**
 * Dars notifications, shared by the open app (MainActivity) and the push service (DarsMessagingService):
 * the ringing incoming call, "missed call", chat messages grouped per chat, lesson reminders and other notices.
 * Uses only the Android SDK.
 */
object DarsNotify {
    // v2 (26 Nov 2026): a silent channel. The ringtone and vibration are played by [Ringing] instead, in a loop
    // until answered / declined / 45 s: the channel's own sound was cut to a blip as "recently noisy" and MIUI
    // ignored its vibration (phone test, 26 Nov 2026). Android channels can't be changed once made, hence v2.
    const val CALLS = "dars_calls_v2"
    private const val OLD_CALLS = "dars_calls_v1"
    const val MESSAGES = "dars_messages_v1"
    const val REMINDERS = "dars_reminders_v1"
    const val GENERAL = "dars_general_v1"
    const val ONGOING = "dars_ongoing_call_v1"
    // Build 83: a call stopped by the person's own "Do not disturb" is listed here without sound or vibration.
    const val MISSED_QUIET = "dars_missed_quiet_v1"
    const val RING_ID = 7001
    private const val GROUP = "dars_chats"
    private const val PREFS = "dars_push"

    fun manager(c: Context): NotificationManager = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun createChannels(c: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        val m = manager(c)
        try {
            m.deleteNotificationChannel(OLD_CALLS)
        } catch (e: Exception) {
        }
        val calls = NotificationChannel(CALLS, "Calls", NotificationManager.IMPORTANCE_HIGH)
        calls.description = "Incoming voice and video calls"
        calls.setSound(null, null)
        calls.enableVibration(false)
        calls.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        val messages = NotificationChannel(MESSAGES, "Messages", NotificationManager.IMPORTANCE_HIGH)
        messages.description = "New chat messages and missed calls"
        val reminders = NotificationChannel(REMINDERS, "Lesson reminders", NotificationManager.IMPORTANCE_HIGH)
        reminders.description = "24 hours, 1 hour and 10 minutes before a lesson"
        val general = NotificationChannel(GENERAL, "Bookings and payments", NotificationManager.IMPORTANCE_DEFAULT)
        general.description = "Bookings, payments, payouts and other notices"
        val ongoing = NotificationChannel(ONGOING, "Call in progress", NotificationManager.IMPORTANCE_LOW)
        ongoing.description = "Shown while you are in a call"
        ongoing.setSound(null, null)
        val quiet = NotificationChannel(MISSED_QUIET, "Missed calls (Do not disturb)", NotificationManager.IMPORTANCE_LOW)
        quiet.description = "Calls that came while Do not disturb was on (no sound)"
        quiet.setSound(null, null)
        quiet.enableVibration(false)
        for (ch in listOf(calls, messages, reminders, general, ongoing, quiet)) m.createNotificationChannel(ch)
    }

    @Suppress("DEPRECATION")
    fun builder(c: Context, channel: String): Notification.Builder =
        if (Build.VERSION.SDK_INT >= 26) Notification.Builder(c, channel) else Notification.Builder(c)

    private fun flags(): Int {
        var f = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= 23) f = f or PendingIntent.FLAG_IMMUTABLE
        return f
    }

    /** Opens the app. [extras] go to the app (call details, which chat to open). */
    fun openApp(c: Context, code: Int, call: Boolean, extras: Map<String, String>): PendingIntent {
        val i = Intent(c, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra("dars_call", call)
        for ((k, v) in extras) i.putExtra(k, v)
        return PendingIntent.getActivity(c, code, i, flags())
    }

    // ------------------------------------------------------------ incoming call
    /** Rings like a phone call (full screen over the lock screen), for up to 45 seconds. */
    @Suppress("DEPRECATION")
    fun ring(c: Context, title: String, body: String, joinLabel: String, declineLabel: String, call: Map<String, String>) {
        createChannels(c)
        val open = openApp(c, 1, true, call + ("dars_action" to "open"))
        val b = builder(c, CALLS)
            .setSmallIcon(android.R.drawable.sym_call_incoming)
            .setContentTitle(title)
            .setContentText(body)
            .setCategory(Notification.CATEGORY_CALL)
            .setPriority(Notification.PRIORITY_MAX)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setContentIntent(open)
            .setFullScreenIntent(open, true)
            .setAutoCancel(true)
            .setOngoing(true)
        if (declineLabel.isNotEmpty() && (call["room"] ?: "").isNotEmpty()) {
            val d = Intent(c, CallActionReceiver::class.java).setAction(CallActionReceiver.DECLINE)
            for ((k, v) in call) d.putExtra(k, v)
            b.addAction(android.R.drawable.ic_menu_close_clear_cancel, declineLabel, PendingIntent.getBroadcast(c, 4, d, flags()))
        }
        b.addAction(android.R.drawable.sym_action_call, joinLabel, openApp(c, 2, true, call + ("dars_action" to "join")))
        if (Build.VERSION.SDK_INT >= 26) b.setTimeoutAfter(45000)
        val n = b.build()
        n.flags = n.flags or Notification.FLAG_INSISTENT
        prefs(c).edit().putString("ringing_room", call["room"] ?: "").apply()
        // Android 12+: the system's own incoming-call card (caller name, big Answer / Decline, shown first and
        // expanded on the lock screen). Falls back to the plain card if the phone refuses it.
        val styled = if (declineLabel.isNotEmpty() && (call["room"] ?: "").isNotEmpty()) callStyle(c, b, title, body, call) else null
        try {
            manager(c).notify(RING_ID, styled ?: n)
        } catch (e: Exception) {
            manager(c).notify(RING_ID, n)
        }
        wakeScreen(c)
        Ringing.start(c, call["room"] ?: "")
    }

    /** The call as Android's CallStyle notification (API 31+), or null. Same Answer / Decline actions as [ring]. */
    private fun callStyle(c: Context, b: Notification.Builder, title: String, body: String, call: Map<String, String>): Notification? {
        if (Build.VERSION.SDK_INT < 31) return null
        return try {
            val who = (call["name"] ?: "").ifEmpty { title }
            val person = android.app.Person.Builder().setName(who).setImportant(true).build()
            val d = Intent(c, CallActionReceiver::class.java).setAction(CallActionReceiver.DECLINE)
            for ((k, v) in call) d.putExtra(k, v)
            val decline = PendingIntent.getBroadcast(c, 4, d, flags())
            val answer = openApp(c, 2, true, call + ("dars_action" to "join"))
            // CallStyle brings its own Answer / Decline buttons: the plain actions would show twice.
            val styled = Notification.Builder.recoverBuilder(c, b.build())
            styled.setActions()
            styled.setContentText(body)
            styled.setStyle(Notification.CallStyle.forIncomingCall(person, decline, answer))
            val n = styled.build()
            n.flags = n.flags or Notification.FLAG_INSISTENT
            n
        } catch (e: Exception) {
            null
        }
    }

    private var wake: android.os.PowerManager.WakeLock? = null

    /**
     * Turns the screen on while the call rings (at most 30 s), so the call card shows on the lock screen even
     * where full-screen calls are not allowed (Xiaomi, Android 14 — phone test, 19 Nov 2026). Needs no special
     * permission; does nothing when the screen is already on.
     */
    @Suppress("DEPRECATION")
    private fun wakeScreen(c: Context) {
        try {
            val pm = c.getSystemService(Context.POWER_SERVICE) as android.os.PowerManager
            if (pm.isInteractive) return
            wake?.let { if (it.isHeld) it.release() }
            wake = pm.newWakeLock(
                android.os.PowerManager.SCREEN_BRIGHT_WAKE_LOCK or android.os.PowerManager.ACQUIRE_CAUSES_WAKEUP,
                "dars:incoming-call",
            ).apply { acquire(30_000L) }
        } catch (e: Exception) {
        }
    }

    /**
     * Signed out on this phone (the app said so): pushes that still arrive for the old account are dropped.
     * Unknown (an app version from before 22 Nov 2026 never said) counts as signed in, as before.
     */
    fun signedOut(c: Context): Boolean = prefs(c).getString("account", null) == ""

    /** Sign-out: no ringing, no chat lines or notices of the old account left in the notification bar. */
    fun clearAll(c: Context) {
        stopRing(c)
        val e = prefs(c).edit()
        for (k in prefs(c).all.keys) if (k.startsWith("chat_")) e.remove(k)
        e.remove("declined_room").apply()
        try {
            manager(c).cancelAll()
        } catch (e: Exception) {
        }
    }

    fun stopRing(c: Context, room: String = "") {
        val ringing = prefs(c).getString("ringing_room", "") ?: ""
        if (room.isEmpty() || room == ringing) {
            Ringing.stop(c)
            manager(c).cancel(RING_ID)
            prefs(c).edit().remove("ringing_room").apply()
            try {
                wake?.let { if (it.isHeld) it.release() }
            } catch (e: Exception) {
            }
            wake = null
        }
    }

    /**
     * Is Dars really in front of the person: resumed, screen on and phone unlocked? An incoming call can start
     * Dars behind the lock screen (resumed but invisible, e.g. when "show on lock screen" is not allowed);
     * that must not count as "open", or missed calls and messages would never show (phone test, 19 Nov 2026).
     */
    fun appVisible(c: Context): Boolean {
        // Window focus too: on Xiaomi a dual app (second Android user) cannot see the main user's lock screen,
        // so the lock check alone said "open" while Dars sat behind it (retest, 19 Nov 2026).
        if (!MainActivity.foreground || !MainActivity.focused) return false
        return try {
            val pm = c.getSystemService(Context.POWER_SERVICE) as android.os.PowerManager
            val km = c.getSystemService(Context.KEYGUARD_SERVICE) as android.app.KeyguardManager
            pm.isInteractive && !km.isKeyguardLocked
        } catch (e: Exception) {
            true
        }
    }

    /** [silent]: the call came while the person's own "Do not disturb" was on (Build 83): no sound, no vibration. */
    @Suppress("DEPRECATION")
    fun missedCall(c: Context, title: String, body: String, conversationId: String, silent: Boolean = false) {
        createChannels(c)
        val b = builder(c, if (silent) MISSED_QUIET else MESSAGES)
            .setSmallIcon(android.R.drawable.sym_call_missed)
            .setContentTitle(title)
            .setContentText(body)
            .setContentIntent(openApp(c, 5, false, mapOf("dars_open" to "chat", "conversation_id" to conversationId)))
            .setAutoCancel(true)
        if (Build.VERSION.SDK_INT >= 30) b.setCategory(Notification.CATEGORY_MISSED_CALL)
        if (silent) {
            b.setPriority(Notification.PRIORITY_LOW).setOnlyAlertOnce(true)
            b.setSound(null)
            b.setVibrate(null)
        }
        manager(c).notify(9000 + (conversationId.hashCode() and 0x3ff), b.build())
    }

    // ------------------------------------------------------------ chat messages, one notification per chat
    private fun chatId(conversationId: String) = 20000 + (conversationId.hashCode() and 0xffff)

    @Suppress("DEPRECATION")
    fun message(c: Context, conversationId: String, title: String, line: String) {
        createChannels(c)
        val key = "chat_$conversationId"
        val lines = try { JSONArray(prefs(c).getString(key, "[]")) } catch (e: Exception) { JSONArray() }
        lines.put(line)
        while (lines.length() > 6) lines.remove(0)
        prefs(c).edit().putString(key, lines.toString()).apply()
        val style = Notification.InboxStyle()
        for (i in 0 until lines.length()) style.addLine(lines.optString(i))
        if (lines.length() > 1) style.setSummaryText("${lines.length()}")
        val b = builder(c, MESSAGES)
            .setSmallIcon(android.R.drawable.sym_action_chat)
            .setContentTitle(title)
            .setContentText(line)
            .setStyle(style)
            .setNumber(lines.length())
            .setCategory(Notification.CATEGORY_MESSAGE)
            .setPriority(Notification.PRIORITY_HIGH)
            .setGroup(GROUP)
            .setContentIntent(openApp(c, chatId(conversationId), false, mapOf("dars_open" to "chat", "conversation_id" to conversationId)))
            .setAutoCancel(true)
        if (Build.VERSION.SDK_INT < 26) b.setDefaults(Notification.DEFAULT_ALL)
        manager(c).notify(chatId(conversationId), b.build())
        updateSummary(c)
    }

    private const val SUMMARY_ID = 19999

    /** Chats that have a message notification now (their lines are kept in prefs until opened). */
    private fun openChats(c: Context): Int =
        prefs(c).all.count { (k, v) -> k.startsWith("chat_") && v is String && v != "[]" }

    /**
     * The "Dars" group header only when two or more chats have notifications. With one chat some phones
     * (Xiaomi) show the empty header as a second notification.
     */
    private fun updateSummary(c: Context) {
        if (Build.VERSION.SDK_INT < 24) return
        if (openChats(c) < 2) {
            manager(c).cancel(SUMMARY_ID)
            return
        }
        val summary = builder(c, MESSAGES)
            .setSmallIcon(android.R.drawable.sym_action_chat)
            .setContentTitle("Dars")
            .setGroup(GROUP)
            .setGroupSummary(true)
            .setAutoCancel(true)
            .build()
        manager(c).notify(SUMMARY_ID, summary)
    }

    fun clearChat(c: Context, conversationId: String) {
        prefs(c).edit().remove("chat_$conversationId").apply()
        manager(c).cancel(chatId(conversationId))
        updateSummary(c)
    }

    // ------------------------------------------------------------ reminders and other notices
    @Suppress("DEPRECATION")
    fun notice(c: Context, channel: String, id: Int, title: String, body: String, urgent: Boolean, extras: Map<String, String>) {
        createChannels(c)
        val b = builder(c, channel)
            .setSmallIcon(if (channel == REMINDERS) android.R.drawable.ic_lock_idle_alarm else android.R.drawable.ic_dialog_info)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setPriority(if (urgent) Notification.PRIORITY_HIGH else Notification.PRIORITY_DEFAULT)
            .setContentIntent(openApp(c, id, false, extras))
            .setAutoCancel(true)
        if (Build.VERSION.SDK_INT < 26) b.setDefaults(Notification.DEFAULT_ALL)
        manager(c).notify(id, b.build())
    }

    /** A message notice from the open app (used before push existed; kept for the web-free fallback). */
    @Suppress("DEPRECATION")
    fun simple(c: Context, title: String, body: String) {
        createChannels(c)
        val b = builder(c, MESSAGES)
            .setSmallIcon(android.R.drawable.sym_action_chat)
            .setContentTitle(title)
            .setContentText(body)
            .setPriority(Notification.PRIORITY_HIGH)
            .setContentIntent(openApp(c, 3, false, mapOf("dars_open" to "notifications")))
            .setAutoCancel(true)
        if (Build.VERSION.SDK_INT < 26) b.setDefaults(Notification.DEFAULT_ALL)
        manager(c).notify((System.currentTimeMillis() % 100000).toInt() + 100, b.build())
    }

    /**
     * The incoming call's sound and vibration, like a phone call: the phone's ringtone in a loop and a repeating
     * vibration until the call is answered, declined or cancelled, or 45 s pass. Follows the ringer switch
     * (Normal: ring + vibrate, Vibrate: vibrate only, Silent / Do not disturb: nothing). A volume button
     * silences it while the call screen is in front, as on a normal phone call; the call card stays.
     * (Build 42 silenced it on "screen off" to copy the power button, but the screen also goes off in a pocket
     * or when the phone's own timer turns it off: phone test 26 Nov 2026, the ring stopped after 7 s.)
     */
    object Ringing {
        private var player: android.media.MediaPlayer? = null
        private var room: String? = null
        private val handler = android.os.Handler(android.os.Looper.getMainLooper())
        private val timeout = Runnable { app?.let { stop(it) } }
        private var app: Context? = null
        private val pattern = longArrayOf(0, 1000, 800)

        val active: Boolean get() = room != null

        fun start(c: Context, r: String) {
            val ctx = c.applicationContext
            if (room != null && room == r) return // the same call announced twice (push + open app)
            stop(ctx)
            room = r
            app = ctx
            handler.postDelayed(timeout, 45_000L)
            val audio = ctx.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val quiet = try {
                Build.VERSION.SDK_INT >= 23 &&
                    manager(ctx).currentInterruptionFilter > NotificationManager.INTERRUPTION_FILTER_ALL
            } catch (e: Exception) {
                false
            }
            if (quiet) return
            val mode = audio.ringerMode
            if (mode == AudioManager.RINGER_MODE_SILENT) return
            if (mode == AudioManager.RINGER_MODE_NORMAL) playTone(ctx)
            vibrate(ctx)
        }

        private fun attrs(): AudioAttributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()

        private fun playTone(c: Context) {
            try {
                val uri = RingtoneManager.getActualDefaultRingtoneUri(c, RingtoneManager.TYPE_RINGTONE)
                    ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                    ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                player = android.media.MediaPlayer().apply {
                    setAudioAttributes(attrs())
                    setDataSource(c, uri)
                    isLooping = true
                    prepare()
                    start()
                }
            } catch (e: Exception) {
                try {
                    player?.release()
                } catch (ignored: Exception) {
                }
                player = null
            }
        }

        @Suppress("DEPRECATION")
        private fun vibrator(c: Context): android.os.Vibrator? = try {
            if (Build.VERSION.SDK_INT >= 31) {
                (c.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as android.os.VibratorManager).defaultVibrator
            } else {
                c.getSystemService(Context.VIBRATOR_SERVICE) as android.os.Vibrator
            }
        } catch (e: Exception) {
            null
        }

        // Vibrates as an alarm: Xiaomi ignores app vibrations marked "ringtone" or "notification"
        // (ignored_ringtone_or_notify_miui, phone tests 26 Nov 2026). Silent mode / Do not disturb are already
        // respected in [start], before this is reached.
        private fun vibeAttrs(): AudioAttributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()

        @Suppress("DEPRECATION")
        private fun vibrate(c: Context) {
            val v = vibrator(c) ?: return
            try {
                if (Build.VERSION.SDK_INT >= 26) {
                    v.vibrate(android.os.VibrationEffect.createWaveform(pattern, 0), vibeAttrs())
                } else {
                    v.vibrate(pattern, 0, vibeAttrs())
                }
            } catch (e: Exception) {
            }
        }

        /** Sound and vibration off; the call itself keeps ringing on screen. */
        fun silence(c: Context) {
            try {
                player?.stop()
            } catch (e: Exception) {
            }
            try {
                player?.release()
            } catch (e: Exception) {
            }
            player = null
            try {
                vibrator(c.applicationContext)?.cancel()
            } catch (e: Exception) {
            }
        }

        fun stop(c: Context) {
            handler.removeCallbacks(timeout)
            silence(c)
            room = null
        }
    }
}
