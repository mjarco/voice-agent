package com.voiceagent.voice_agent

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Opens a file of the owner's tree in another app (F7): the Dart side puts a
 * copy under the cache's `tree-files/`, shared read-only by the app's
 * FileProvider (`res/xml/tree_files.xml`), and this sends `ACTION_VIEW` with
 * a read grant. Answers false when no app takes the type.
 */
class FileOpenBridge(private val activity: Activity) : MethodChannel.MethodCallHandler {

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "open") {
            result.notImplemented()
            return
        }
        val path = call.argument<String>("path")
        if (path == null) {
            result.error("path", "no path", null)
            return
        }
        val mime = call.argument<String>("mime") ?: "*/*"
        try {
            val uri = FileProvider.getUriForFile(
                activity,
                "${activity.packageName}.files",
                File(path),
            )
            val intent = Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, mime)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            activity.startActivity(Intent.createChooser(intent, null))
            result.success(true)
        } catch (e: ActivityNotFoundException) {
            result.success(false)
        } catch (e: IllegalArgumentException) {
            result.error("path", e.message, null)
        }
    }
}
