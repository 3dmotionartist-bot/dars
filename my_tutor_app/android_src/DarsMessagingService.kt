package com.dars.my_tutor_app

import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

/**
 * Round D (D1): push notifications from the push-notifications edge function (Firebase Cloud Messaging).
 * They are "data" messages, so this code shows them the same way whether the app is open, in the background
 * or closed: incoming calls ring full screen, messages are grouped per chat, reminders and notices as usual.
 * While the app is open on screen it shows chats and calls itself, so nothing is doubled here.
 */
class DarsMessagingService : FirebaseMessagingService() {
    override fun onNewToken(token: String) {
        // The app sends it to the server the next time it opens (Backend: save_device_token).
        DarsNotify.prefs(this).edit().putString("token", token).apply()
    }

    private fun muted(conversationId: String): Boolean {
        if (conversationId.isEmpty()) return false
        return try {
            val p = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
            (p.getString("flutter.dars_muted", "") ?: "").split(",").contains(conversationId)
        } catch (e: Exception) {
            false
        }
    }

    override fun onMessageReceived(message: RemoteMessage) {
        val d = message.data
        val type = d["type"] ?: return
        val ar = (DarsNotify.prefs(this).getString("lang", "ar") ?: "ar") != "en"
        // Round H1: server notifications carry their Arabic (title_ar / body_ar) in their data.
        val title = (if (ar) d["title_ar"] else null) ?: d["title"] ?: "Dars"
        val body = (if (ar) d["body_ar"] else null) ?: d["body"] ?: ""
        val open = DarsNotify.appVisible(this)
        // One short line per push (no message text), so a phone log shows what arrived and what was done.
        val out = DarsNotify.signedOut(this)
        android.util.Log.i("DarsPush", "type=$type open=$open signedOut=$out room=${d["room"] ?: ""} conv=${d["conversation_id"] ?: ""}")
        // Signed out here: the server may still have this phone's address (sign-out while offline), but the
        // old account's calls and messages must not show on it.
        if (out) return
        // Round I1c: a push for another account (this phone switched accounts) or a call this account made
        // itself never shows or rings. Older servers send neither field, and then nothing changes.
        val me = DarsNotify.prefs(this).getString("account", null) ?: ""
        val forUser = d["for_user"] ?: ""
        val sender = d["sender_id"] ?: ""
        if (me.isNotEmpty() && ((forUser.isNotEmpty() && forUser != me) || (type == "call" && sender.isNotEmpty() && sender == me))) {
            android.util.Log.i("DarsPush", "dropped: for=$forUser sender=$sender me=$me")
            return
        }
        when (type) {
            "call" -> {
                val room = d["room"] ?: return
                if (DarsNotify.prefs(this).getString("declined_room", "") == room) return
                // Batch 3-fix2: a call push that arrives more than a minute late (the phone was offline) never rings.
                if (callPushTooOld(d["sent_at"], message.sentTime, System.currentTimeMillis())) {
                    android.util.Log.i("DarsPush", "dropped old call: room=$room sent_at=${d["sent_at"]} fcm=${message.sentTime}")
                    return
                }
                val call = mapOf(
                    "room" to room,
                    "video" to (d["video"] ?: "true"),
                    "name" to (d["name"] ?: title),
                    "conversation_id" to (d["conversation_id"] ?: ""),
                    "sent_at" to (d["sent_at"] ?: ""),
                )
                // App open: its own ringing screen (it may have missed the call through live updates).
                if (open && MainActivity.deliverIncomingCall(call)) return
                DarsNotify.ring(this, title, body, if (ar) "انضم" else "Join", if (ar) "رفض" else "Decline", call)
            }
            "missed_call" -> {
                DarsNotify.stopRing(this, d["room"] ?: "")
                // Always in the notification bar: the in-app notice can be hidden (behind the lock screen).
                // Build 83: a call the server stopped because of the callee's own "Do not disturb" (dnd = "true")
                // is listed without sound or vibration.
                DarsNotify.missedCall(this, title, body, d["conversation_id"] ?: "", d["dnd"] == "true")
            }
            // Round G3: a chat muted in Dars makes no notification on this phone (calls still ring).
            "message" -> if (!open && !muted(d["conversation_id"] ?: "")) DarsNotify.message(this, d["conversation_id"] ?: "", title, body)
            // Batch 4: this phone already rings for this lesson and time by itself (an alarm planned by the app).
            // Tester 18 Dec: nor for a lesson the person is already inside on this phone.
            "reminder" -> if (!LessonAlarm.planned(this, d["lesson_id"] ?: "", d["kind"] ?: "") &&
                !LessonAlarm.inLesson(this, d["lesson_id"] ?: "")) DarsNotify.notice(
                this, DarsNotify.REMINDERS, 30000 + ((d["lesson_id"] ?: "") + (d["kind"] ?: "")).hashCode().and(0xffff),
                title, body, true, mapOf("dars_open" to "lessons"),
            )
            // Batch 4: a nudge, or a lesson that starts now, rings with the person's chosen sound.
            // Session 1 (6): the start of a lesson this phone already rings for by itself is not shown twice.
            else -> if (d["event"] == "lesson_start" && LessonAlarm.planned(this, d["lesson_id"] ?: "", "start")) {
                // the planned alarm rings at the start
            } else if (d["event"] == "lesson_start" && LessonAlarm.inLesson(this, d["lesson_id"] ?: "")) {
                // Tester 18 Dec: already inside this lesson on this phone
            } else if (!open && (d["event"] == "nudge" || d["event"] == "lesson_start")) LessonAlarm.alert(
                this, 40000 + ((d["lesson_id"] ?: "") + (d["event"] ?: "") + (d["by_user"] ?: "")).hashCode().and(0xffff),
                // Night session 24 Dec (5): "starts now" only when it does by this phone's clock
                if (d["event"] == "lesson_start") startTitle(d["starts_at"], ar) ?: title else title,
                if (d["event"] == "lesson_start") startBody(d["starts_at"], ar) ?: body else body,
                LessonAlarm.ringSound(this), if (d["event"] == "nudge") "notifications" else "lessons",
                // Session 2 (I.6): "your lesson starts now" has a Join button that opens the lesson
                if (d["event"] == "lesson_start") (d["lesson_id"] ?: "") else "",
                if (d["event"] == "lesson_start") (if (ar) "انضم" else "Join") else "",
            ) else if (!open) DarsNotify.notice(
                this, DarsNotify.GENERAL, 60000 + (d["notification_id"] ?: body).hashCode().and(0xffff),
                // Batch 3-fix (E.6): which notification was tapped, so "age change to approve" opens the approval sheet.
                title, body, d["urgent"] == "true", mapOf("dars_open" to "notifications", "dars_notification" to (d["notification_id"] ?: "")),
            )
        }
    }

    /** Night session 24 Dec (5): minutes until [startsAt] (ISO) when more than a minute away, else null. */
    private fun minutesLeft(startsAt: String?): Long? {
        if (startsAt.isNullOrEmpty() || android.os.Build.VERSION.SDK_INT < 26) return null
        return try {
            val ms = java.time.OffsetDateTime.parse(startsAt.replace(" ", "T")).toInstant().toEpochMilli() - System.currentTimeMillis()
            if (ms > 60_000L) (ms + 30_000L) / 60_000L else null
        } catch (e: Exception) { null }
    }

    private fun startTitle(startsAt: String?, ar: Boolean): String? = minutesLeft(startsAt)?.let {
        if (ar) "درسك يبدأ بعد $it ${if (it <= 10) "دقائق" else "دقيقة"}" else "Your lesson starts in $it minutes"
    }

    private fun startBody(startsAt: String?, ar: Boolean): String? = minutesLeft(startsAt)?.let {
        if (ar) "افتح درس للدخول عندما يبدأ." else "Open Dars to join when it starts."
    }

    /** Batch 3-fix2: older than [maxMs] by the server's send time (sent_at, ISO) or Firebase's (ms). */
    private fun callPushTooOld(sentAt: String?, fcmSentMs: Long, nowMs: Long, maxMs: Long = 60_000L): Boolean {
        val serverMs = try {
            if (sentAt.isNullOrEmpty() || android.os.Build.VERSION.SDK_INT < 26) 0L
            else java.time.OffsetDateTime.parse(sentAt).toInstant().toEpochMilli()
        } catch (e: Throwable) { 0L }
        val sent = maxOf(serverMs, fcmSentMs)
        return sent > 0L && nowMs - sent > maxMs
    }
}
