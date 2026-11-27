package com.shinga.app

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.os.ParcelFileDescriptor
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val executor = Executors.newSingleThreadExecutor()
    private var pending: MethodChannel.Result? = null
    private var pendingBytes: ByteArray? = null
    private var exportChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        exportChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shinga/plugin_log_export")
        exportChannel!!.setMethodCallHandler { call, result ->
                if (call.method != "save") {
                    result.notImplemented()
                } else if (pending != null) {
                    result.error("busy", "A save is already in progress", null)
                } else {
                    val bytes = call.argument<ByteArray>("bytes")
                    val name = call.argument<String>("name")
                    if (bytes == null || name == null) {
                        result.error("invalid", "Missing document data", null)
                    } else {
                        pending = result
                        pendingBytes = bytes
                        try {
                            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "application/json"
                                putExtra(Intent.EXTRA_TITLE, name)
                            }
                            startActivityForResult(intent, 7184)
                        } catch (error: Exception) {
                            pending = null
                            pendingBytes = null
                            result.error("save_failed", "Could not open save dialog", null)
                        }
                    }
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 7184) return
        val result = pending ?: return
        val bytes = pendingBytes
        pendingBytes = null
        if (resultCode == Activity.RESULT_CANCELED) {
            pending = null
            result.success(false)
            return
        }
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null || bytes == null) {
            pending = null
            result.error("save_failed", "No document returned", null)
            return
        }
        executor.execute {
            try {
                val descriptor = contentResolver.openFileDescriptor(uri, "w")
                    ?: throw IllegalStateException("Document unavailable")
                ParcelFileDescriptor.AutoCloseOutputStream(descriptor).use { stream -> stream.write(bytes) }
                runOnUiThread {
                    if (pending === result) {
                        pending = null
                        result.success(true)
                    }
                }
            } catch (error: Exception) {
                runOnUiThread {
                    if (pending === result) {
                        pending = null
                        result.error("save_failed", "Could not write document", null)
                    }
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        exportChannel?.setMethodCallHandler(null)
        exportChannel = null
        pending?.error("cancelled", "Flutter engine detached", null)
        pending = null
        pendingBytes = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        pending?.error("cancelled", "Activity destroyed", null)
        pending = null
        pendingBytes = null
        executor.shutdown()
        super.onDestroy()
    }
}
