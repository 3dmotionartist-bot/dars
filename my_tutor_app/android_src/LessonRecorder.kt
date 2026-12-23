package com.dars.my_tutor_app

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.util.Log
import java.io.File
import java.lang.reflect.InvocationHandler
import java.lang.reflect.Method
import java.lang.reflect.Proxy
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Feature 7 (21 Dec 2026): lesson recording, voice only.
 *
 * Records the sound the call already has, so the microphone is never opened twice:
 *  - "mic": my own voice, as the call captures it (silence while the call's microphone is off),
 *  - "peer": the other person's voice, as the call plays it (only when their device can't record itself).
 * The samples come from flutter_webrtc's audio module (the same hooks its own recorder uses). They are found
 * by reflection, because flutter_webrtc keeps the WebRTC classes to itself; the version is pinned in pubspec.yaml
 * and the classes are kept by proguard-rules.pro. If anything is missing, start() answers "unsupported" and the
 * other device records instead.
 * Each piece is AAC in an .m4a file (about 14 MB an hour, mono 32 kbps).
 */
class LessonRecorder private constructor(private val kind: String, private val file: File) {

    private var codec: MediaCodec? = null
    private var muxer: MediaMuxer? = null
    private var track = -1
    private var muxing = false
    private var rate = 0
    private var samples = 0L
    private var failed = false
    private var bytesOut = 0L
    private val info = MediaCodec.BufferInfo()

    @Synchronized
    private fun feed(data: ByteArray, sampleRate: Int, channels: Int, silent: Boolean) {
        if (failed) return
        try {
            if (codec == null) open(sampleRate)
            if (sampleRate != rate) return // the call changed its sound format: keep the piece as it is
            val mono = toMono(data, channels, silent)
            val c = codec ?: return
            var off = 0
            while (off < mono.size) {
                val i = c.dequeueInputBuffer(2000)
                if (i < 0) break // the encoder is behind: drop this bit rather than hold up the call
                val buf = c.getInputBuffer(i) ?: break
                buf.clear()
                val n = minOf(buf.remaining(), mono.size - off)
                buf.put(mono, off, n)
                val us = samples * 1_000_000L / rate
                c.queueInputBuffer(i, 0, n, us, 0)
                samples += n / 2
                off += n
            }
            drain(false)
        } catch (e: Exception) {
            Log.w(TAG, "record $kind: ${e.message}")
            failed = true
        }
    }

    private fun open(sampleRate: Int) {
        rate = sampleRate
        val f = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, sampleRate, 1)
        f.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
        f.setInteger(MediaFormat.KEY_BIT_RATE, 32000)
        f.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384)
        val c = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
        c.configure(f, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        c.start()
        codec = c
        file.parentFile?.mkdirs()
        muxer = MediaMuxer(file.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
    }

    private fun drain(end: Boolean) {
        val c = codec ?: return
        val m = muxer ?: return
        var waits = 0
        while (true) {
            val o = c.dequeueOutputBuffer(info, if (end) 10_000 else 0)
            if (o == MediaCodec.INFO_TRY_AGAIN_LATER) {
                if (!end || ++waits > 100) return else continue
            }
            if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                track = m.addTrack(c.outputFormat)
                m.start()
                muxing = true
                continue
            }
            if (o < 0) continue
            val buf = c.getOutputBuffer(o)
            if (buf != null && info.size > 0 && muxing && (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) {
                buf.position(info.offset)
                buf.limit(info.offset + info.size)
                m.writeSampleData(track, buf, info)
                bytesOut += info.size
            }
            c.releaseOutputBuffer(o, false)
            if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) return
        }
    }

    /** Closes the file; returns {path, ms, bytes} or null if nothing was recorded. */
    @Synchronized
    private fun finish(): Map<String, Any>? {
        val c = codec
        try {
            if (c != null && !failed) {
                val i = c.dequeueInputBuffer(10_000)
                if (i >= 0) c.queueInputBuffer(i, 0, 0, samples * 1_000_000L / maxOf(rate, 1), MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                drain(true)
            }
        } catch (e: Exception) {
            Log.w(TAG, "finish $kind: ${e.message}")
        }
        try { c?.stop() } catch (ignored: Exception) {}
        try { c?.release() } catch (ignored: Exception) {}
        try { if (muxing) muxer?.stop() } catch (ignored: Exception) {}
        try { muxer?.release() } catch (ignored: Exception) {}
        codec = null
        muxer = null
        val ms = if (rate > 0) samples * 1000 / rate else 0
        if (!muxing || bytesOut == 0L || !file.exists() || file.length() == 0L) {
            file.delete()
            return null
        }
        return mapOf("path" to file.absolutePath, "ms" to ms, "bytes" to file.length())
    }

    companion object {
        private const val TAG = "DarsRecorder"

        // Test round 1 (Z.13, 23 Dec): the student left the room while recording and came back: Dars froze (ANR).
        // stop() held this object's lock while it unhooked from flutter_webrtc (which takes the audio module's
        // lock), while the audio thread, inside that module's lock, waited for this object's lock in current().
        // Each waited for the other for ever, and the next start() (on the main thread) waited too.
        // Now the audio thread never takes a lock here (concurrent maps), the lock [ctl] only guards the short
        // start / stop bookkeeping, and the file is closed outside it.
        private val live = java.util.concurrent.ConcurrentHashMap<String, LessonRecorder>()
        private val hooks = java.util.concurrent.ConcurrentHashMap<String, Any>()
        private val ctl = Any()

        /** The call's microphone is off: "mic" records silence. */
        @Volatile var micMuted = false

        @Volatile private var getData: Method? = null
        @Volatile private var getRate: Method? = null
        @Volatile private var getChannels: Method? = null

        fun start(kind: String, path: String): String {
            if (kind != "mic" && kind != "peer") return "error"
            synchronized(ctl) {
                if (live.containsKey(kind)) return "ok"
                if (!hook(kind)) return "unsupported"
                live[kind] = LessonRecorder(kind, File(path))
                return "ok"
            }
        }

        fun stop(kind: String): Map<String, Any>? {
            val r = synchronized(ctl) {
                val r = live.remove(kind) ?: return null
                unhook(kind)
                r
            }
            return r.finish() // outside [ctl]: closing the file can take a moment
        }

        fun stopAll() {
            for (k in live.keys.toList()) stop(k)
        }

        private fun current(kind: String): LessonRecorder? = live[kind]

        /** flutter_webrtc's MethodCallHandlerImpl, which holds the audio module's sample hooks. */
        private fun handler(): Any? {
            val plugin = Class.forName("com.cloudwebrtc.webrtc.FlutterWebRTCPlugin").getField("sharedSingleton").get(null) ?: return null
            val f = plugin.javaClass.getDeclaredField("methodCallHandler")
            f.isAccessible = true
            return f.get(plugin)
        }

        private fun hook(kind: String): Boolean {
            return try {
                val h = handler() ?: return false
                val adapterField = if (kind == "mic") "recordSamplesReadyCallbackAdapter" else "playbackSamplesReadyCallbackAdapter"
                val adapter = h.javaClass.getField(adapterField).get(h) ?: return false
                val iface = Class.forName(
                    if (kind == "mic") "org.webrtc.audio.JavaAudioDeviceModule\$SamplesReadyCallback"
                    else "org.webrtc.audio.JavaAudioDeviceModule\$PlaybackSamplesReadyCallback"
                )
                val proxy = Proxy.newProxyInstance(iface.classLoader, arrayOf(iface), InvocationHandler { self, m, args ->
                    when (m.name) {
                        "onWebRtcAudioRecordSamplesReady", "onWebRtcAudioTrackSamplesReady" -> {
                            val s = args?.getOrNull(0)
                            if (s != null) onSamples(kind, s)
                            null
                        }
                        "hashCode" -> System.identityHashCode(self)
                        "equals" -> self === args?.getOrNull(0)
                        "toString" -> "DarsRecorderHook($kind)"
                        else -> null
                    }
                })
                adapter.javaClass.getMethod("addCallback", iface).invoke(adapter, proxy)
                hooks[kind] = proxy
                true
            } catch (e: Throwable) {
                Log.w(TAG, "no audio hook for $kind: ${e.message}")
                false
            }
        }

        private fun unhook(kind: String) {
            val proxy = hooks.remove(kind) ?: return
            try {
                val h = handler() ?: return
                val adapterField = if (kind == "mic") "recordSamplesReadyCallbackAdapter" else "playbackSamplesReadyCallbackAdapter"
                val adapter = h.javaClass.getField(adapterField).get(h) ?: return
                val iface = proxy.javaClass.interfaces.first()
                adapter.javaClass.getMethod("removeCallback", iface).invoke(adapter, proxy)
            } catch (e: Throwable) {
                Log.w(TAG, "unhook $kind: ${e.message}")
            }
        }

        private fun onSamples(kind: String, s: Any) {
            val r = current(kind) ?: return
            try {
                val c = s.javaClass
                val gd = getData ?: c.getMethod("getData").also { getData = it }
                val gr = getRate ?: c.getMethod("getSampleRate").also { getRate = it }
                val gc = getChannels ?: c.getMethod("getChannelCount").also { getChannels = it }
                val data = gd.invoke(s) as? ByteArray ?: return
                val rate = (gr.invoke(s) as? Int) ?: return
                val ch = (gc.invoke(s) as? Int) ?: 1
                r.feed(data, rate, ch, kind == "mic" && micMuted)
            } catch (e: Throwable) {
                Log.w(TAG, "samples $kind: ${e.message}")
            }
        }

        /** 16-bit PCM, any number of channels → mono (zeros when [silent]). */
        private fun toMono(data: ByteArray, channels: Int, silent: Boolean): ByteArray {
            val ch = maxOf(1, channels)
            val frames = data.size / (2 * ch)
            val out = ByteArray(frames * 2)
            if (silent) return out
            if (ch == 1) {
                System.arraycopy(data, 0, out, 0, frames * 2)
                return out
            }
            val inp = ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN)
            val o = ByteBuffer.wrap(out).order(ByteOrder.LITTLE_ENDIAN)
            for (f in 0 until frames) {
                var sum = 0
                for (k in 0 until ch) sum += inp.getShort((f * ch + k) * 2).toInt()
                o.putShort(f * 2, (sum / ch).toShort())
            }
            return out
        }
    }
}
