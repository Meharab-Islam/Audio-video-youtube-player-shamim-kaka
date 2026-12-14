package com.shamim.video_player_app

import android.app.Activity
import android.app.RecoverableSecurityException
import android.content.ContentUris
import android.content.ContentValues
import android.content.Intent
import android.content.IntentSender
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream

/**
 * Small MediaStore bridge used by the Dart side:
 *  - rename: rename a phone video/audio (asks the user for permission when needed)
 *  - saveToMediaStore: copy a downloaded file into Movies/ or Music/ so it
 *    shows up in the library.
 */
class MainActivity : AudioServiceActivity() {
    private val channelName = "media_store"
    private val reqWrite = 4711

    private var pendingResult: MethodChannel.Result? = null
    private var pendingRename: (() -> Boolean)? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NewPipeBridge.register(flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "rename" -> rename(
                        call.argument<String>("id")!!.toLong(),
                        call.argument<String>("name")!!,
                        call.argument<Boolean>("audio") ?: false,
                        result,
                    )
                    "saveToMediaStore" -> {
                        try {
                            saveToMediaStore(
                                call.argument<String>("path")!!,
                                call.argument<String>("name")!!,
                                call.argument<String>("mime")!!,
                                call.argument<Boolean>("audio") ?: false,
                            )
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("save_failed", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun collection(audio: Boolean): Uri =
        if (audio) MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        else MediaStore.Video.Media.EXTERNAL_CONTENT_URI

    private fun rename(id: Long, name: String, audio: Boolean, result: MethodChannel.Result) {
        val uri = ContentUris.withAppendedId(collection(audio), id)
        val doUpdate: () -> Boolean = {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.TITLE, name.substringBeforeLast('.'))
            }
            contentResolver.update(uri, values, null, null) > 0
        }
        try {
            result.success(doUpdate())
        } catch (e: SecurityException) {
            // The file belongs to another app: ask the user.
            val sender: IntentSender? = when {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.R ->
                    MediaStore.createWriteRequest(contentResolver, listOf(uri)).intentSender
                Build.VERSION.SDK_INT == Build.VERSION_CODES.Q && e is RecoverableSecurityException ->
                    e.userAction.actionIntent.intentSender
                else -> null
            }
            if (sender == null) {
                result.error("no_permission", e.message, null)
                return
            }
            pendingResult = result
            pendingRename = doUpdate
            startIntentSenderForResult(sender, reqWrite, null, 0, 0, 0)
        } catch (e: Exception) {
            result.error("rename_failed", e.message, null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != reqWrite) return
        val result = pendingResult ?: return
        val action = pendingRename
        pendingResult = null
        pendingRename = null
        if (resultCode != Activity.RESULT_OK || action == null) {
            result.success(false)
            return
        }
        try {
            result.success(action())
        } catch (e: Exception) {
            result.error("rename_failed", e.message, null)
        }
    }

    private fun saveToMediaStore(path: String, name: String, mime: String, audio: Boolean) {
        val src = File(path)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.MIME_TYPE, mime)
                put(
                    MediaStore.MediaColumns.RELATIVE_PATH,
                    if (audio) "${Environment.DIRECTORY_MUSIC}/Vplayer"
                    else "${Environment.DIRECTORY_MOVIES}/Vplayer",
                )
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val uri = contentResolver.insert(collection(audio), values)
                ?: throw IllegalStateException("MediaStore insert failed")
            contentResolver.openOutputStream(uri)!!.use { out ->
                FileInputStream(src).use { it.copyTo(out) }
            }
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            contentResolver.update(uri, values, null, null)
        } else {
            val dir = getExternalFilesDir(
                if (audio) Environment.DIRECTORY_MUSIC else Environment.DIRECTORY_MOVIES
            )!!
            val dest = File(dir, name)
            src.copyTo(dest, overwrite = true)
            MediaScannerConnection.scanFile(this, arrayOf(dest.path), arrayOf(mime), null)
        }
    }
}
