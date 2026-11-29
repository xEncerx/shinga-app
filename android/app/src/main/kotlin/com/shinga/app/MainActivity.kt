package com.shinga.app

import android.app.Activity
import android.content.Intent
import android.content.Context
import android.content.BroadcastReceiver
import android.content.IntentFilter
import android.os.Build
import android.net.Proxy
import android.net.ConnectivityManager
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
    private var proxyChannel: MethodChannel? = null
    private val proxyReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == Proxy.PROXY_CHANGE_ACTION) {
                proxyChannel?.invokeMethod("changed", null)
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        proxyChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shinga/system_proxy")
        proxyChannel!!.setMethodCallHandler { call, result ->
            if (call.method != "read") {
                result.notImplemented()
            } else {
                try {
                    val proxy = (getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager).defaultProxy
                    result.success(if (proxy == null) null else mapOf(
                        "host" to proxy.host,
                        "port" to proxy.port,
                        "exclusions" to proxy.exclusionList.toList(),
                        "pac" to proxy.pacFileUrl.toString()
                    ))
                } catch (error: Exception) {
                    result.error("proxy_read_failed", "Could not read system proxy", null)
                }
            }
        }
        val proxyFilter = IntentFilter(Proxy.PROXY_CHANGE_ACTION)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(proxyReceiver, proxyFilter, Context.RECEIVER_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(proxyReceiver, proxyFilter)
        }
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
        unregisterReceiver(proxyReceiver)
        proxyChannel?.setMethodCallHandler(null)
        proxyChannel = null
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
