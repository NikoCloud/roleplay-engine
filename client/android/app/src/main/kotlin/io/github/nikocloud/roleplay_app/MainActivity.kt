package io.github.nikocloud.roleplay_app

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayInputStream
import java.io.File
import java.io.InputStream
import kotlin.concurrent.thread

/** Lets the user pick where a file goes, which file_selector can't do here. */
class MainActivity : FlutterActivity() {
    private var source: (() -> InputStream)? = null
    private var answer: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "roleplay_app/files")
            .setMethodCallHandler { call, result ->
                if (call.method != "save") {
                    result.notImplemented()
                } else if (answer != null) {
                    result.error("busy", null, null)
                } else {
                    val path = call.argument<String>("path")
                    val bytes = call.argument<ByteArray>("bytes")
                    source = if (path != null) {
                        { File(path).inputStream() }
                    } else {
                        { ByteArrayInputStream(bytes!!) }
                    }
                    answer = result
                    val pick = Intent(Intent.ACTION_CREATE_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType(call.argument<String>("type"))
                        .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
                    try {
                        @Suppress("DEPRECATION")
                        startActivityForResult(pick, SAVE)
                    } catch (_: ActivityNotFoundException) {
                        finish { it.error("no picker", null, null) }
                    }
                }
            }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != SAVE) {
            @Suppress("DEPRECATION")
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val place = data?.data
        val content = source
        if (resultCode != Activity.RESULT_OK || place == null || content == null) {
            finish { it.success(false) }
            return
        }
        // The place can be a cloud drive, which may take a while.
        thread {
            val written = runCatching {
                contentResolver.openOutputStream(place, "wt")!!.use { out ->
                    content().use { it.copyTo(out) }
                }
            }.isSuccess
            runOnUiThread {
                finish { if (written) it.success(true) else it.error("write", null, null) }
            }
        }
    }

    private fun finish(reply: (MethodChannel.Result) -> Unit) {
        val waiting = answer
        answer = null
        source = null
        waiting?.let(reply)
    }

    private companion object {
        const val SAVE = 4201
    }
}
