package com.shamim.video_player_app

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import okhttp3.OkHttpClient
import okhttp3.RequestBody.Companion.toRequestBody
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.downloader.Downloader
import org.schabi.newpipe.extractor.downloader.Request
import org.schabi.newpipe.extractor.downloader.Response
import org.schabi.newpipe.extractor.exceptions.ReCaptchaException
import org.schabi.newpipe.extractor.stream.DeliveryMethod
import org.schabi.newpipe.extractor.stream.StreamInfo
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * YouTube stream links through NewPipe's extractor (the library the NewPipe
 * app uses). Dart calls "streams" with a video id and gets back the
 * progressive (directly downloadable) audio, muxed and video-only streams.
 */
object NewPipeBridge {
    const val UA =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:128.0) Gecko/20100101 Firefox/128.0"

    private val client = OkHttpClient.Builder()
        .readTimeout(30, TimeUnit.SECONDS)
        .build()
    private val pool = Executors.newFixedThreadPool(2)
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var ready = false

    private object Dl : Downloader() {
        override fun execute(request: Request): Response {
            val data = request.dataToSend()
            val body = data?.toRequestBody(null, 0, data.size)
            val b = okhttp3.Request.Builder()
                .method(request.httpMethod(), body)
                .url(request.url())
                .addHeader("User-Agent", UA)
            for ((name, values) in request.headers()) {
                b.removeHeader(name)
                for (v in values) b.addHeader(name, v)
            }
            client.newCall(b.build()).execute().use { r ->
                if (r.code == 429) {
                    throw ReCaptchaException("reCaptcha Challenge requested", request.url())
                }
                return Response(
                    r.code, r.message, r.headers.toMultimap(),
                    r.body?.string(), r.request.url.toString(),
                )
            }
        }
    }

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "newpipe").setMethodCallHandler { call, result ->
            when (call.method) {
                "streams" -> {
                    val id = call.argument<String>("id")!!
                    pool.execute {
                        try {
                            val out = streams(id)
                            main.post { result.success(out) }
                        } catch (e: Throwable) {
                            android.util.Log.w("NewPipe", "streams $id failed", e)
                            main.post {
                                result.error("newpipe", e.javaClass.simpleName + ": " + (e.message ?: ""), null)
                            }
                        }
                    }
                }
                "mux" -> {
                    val v = call.argument<String>("video")!!
                    val a = call.argument<String>("audio")!!
                    val out = call.argument<String>("out")!!
                    pool.execute {
                        try {
                            mux(v, a, out)
                            main.post { result.success(out) }
                        } catch (e: Throwable) {
                            android.util.Log.w("NewPipe", "mux failed", e)
                            main.post { result.error("mux", e.toString(), null) }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    @Synchronized
    private fun init() {
        if (!ready) {
            NewPipe.init(Dl)
            ready = true
        }
    }

    private fun streams(id: String): Map<String, Any?> {
        init()
        val info = StreamInfo.getInfo(
            ServiceList.YouTube, "https://www.youtube.com/watch?v=$id",
        )
        val audio = info.audioStreams
            .filter { it.deliveryMethod == DeliveryMethod.PROGRESSIVE_HTTP && it.isUrl }
            .map {
                mapOf(
                    "url" to it.content,
                    "bitrate" to it.averageBitrate,
                    "ext" to (it.format?.suffix ?: "m4a"),
                    "mime" to (it.format?.mimeType ?: ""),
                )
            }
        fun video(list: List<org.schabi.newpipe.extractor.stream.VideoStream>) = list
            .filter { it.deliveryMethod == DeliveryMethod.PROGRESSIVE_HTTP && it.isUrl }
            .map {
                mapOf(
                    "url" to it.content,
                    "height" to it.height,
                    "codec" to (it.codec ?: ""),
                    "ext" to (it.format?.suffix ?: "mp4"),
                    "mime" to (it.format?.mimeType ?: ""),
                )
            }
        android.util.Log.i(
            "NewPipe",
            "streams $id audio=${audio.size} muxed=${info.videoStreams.size} " +
                "videoOnly=${info.videoOnlyStreams.size}",
        )
        return mapOf(
            "title" to info.name,
            "userAgent" to UA,
            "audio" to audio,
            "muxed" to video(info.videoStreams),
            "videoOnly" to video(info.videoOnlyStreams),
        )
    }

    /** Joins a video-only mp4 and an m4a audio file into one mp4. */
    private fun mux(videoPath: String, audioPath: String, outPath: String) {
        val muxer = android.media.MediaMuxer(
            outPath, android.media.MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4,
        )
        val sources = listOf(videoPath to "video/", audioPath to "audio/")
        val extractors = mutableListOf<Pair<android.media.MediaExtractor, Int>>()
        for ((path, prefix) in sources) {
            val ex = android.media.MediaExtractor()
            ex.setDataSource(path)
            var track = -1
            for (i in 0 until ex.trackCount) {
                val mime = ex.getTrackFormat(i)
                    .getString(android.media.MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith(prefix)) { track = i; break }
            }
            require(track >= 0) { "no $prefix track in $path" }
            ex.selectTrack(track)
            extractors += ex to muxer.addTrack(ex.getTrackFormat(track))
        }
        muxer.start()
        val buf = java.nio.ByteBuffer.allocate(4 * 1024 * 1024)
        val info = android.media.MediaCodec.BufferInfo()
        for ((ex, outTrack) in extractors) {
            while (true) {
                val size = ex.readSampleData(buf, 0)
                if (size < 0) break
                info.offset = 0
                info.size = size
                info.presentationTimeUs = ex.sampleTime
                info.flags = if (ex.sampleFlags and android.media.MediaExtractor.SAMPLE_FLAG_SYNC != 0)
                    android.media.MediaCodec.BUFFER_FLAG_KEY_FRAME else 0
                muxer.writeSampleData(outTrack, buf, info)
                ex.advance()
            }
            ex.release()
        }
        muxer.stop()
        muxer.release()
    }
}
