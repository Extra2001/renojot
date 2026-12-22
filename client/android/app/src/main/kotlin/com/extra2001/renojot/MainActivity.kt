package com.extra2001.renojot

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.OutputStream
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val createRequest = 0x4E6A
    private val disk = Executors.newSingleThreadExecutor()
    private var picker: MethodChannel.Result? = null
    private var busy = false

    // Only the serial disk executor touches these. Dart awaits each reply
    // before sending another chunk, including for slow cloud providers.
    private var document: Uri? = null
    private var output: OutputStream? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "renojot/export")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "create" -> {
                        if (busy) {
                            result.error("busy", "已有导出任务", null)
                            return@setMethodCallHandler
                        }
                        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = call.argument<String>("mime")
                            putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
                        }
                        busy = true
                        picker = result
                        try {
                            startActivityForResult(intent, createRequest)
                        } catch (_: Exception) {
                            picker = null
                            busy = false
                            result.error("picker", "无法打开系统保存窗口", null)
                        }
                    }
                    "write" -> disk.execute {
                        try {
                            checkNotNull(output).write(call.arguments as ByteArray)
                            result.success(null)
                        } catch (_: Exception) {
                            result.error("write", "无法写入文件", null)
                        }
                    }
                    "finish", "abort" -> disk.execute {
                        try {
                            if (call.method == "finish") {
                                checkNotNull(output).close()
                                output = null
                                document = null
                            } else {
                                discard()
                            }
                            runOnUiThread {
                                busy = false
                                result.success(null)
                            }
                        } catch (_: Exception) {
                            // A failing close is followed by abort on the Dart side.
                            runOnUiThread {
                                if (call.method == "abort") busy = false
                                result.error(call.method, "无法完成文件保存或清理", null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != createRequest) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = picker ?: return
        picker = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            busy = false
            if (resultCode == Activity.RESULT_CANCELED) result.success(false)
            else result.error("picker", "未选择保存位置", null)
            return
        }
        disk.execute {
            document = uri
            try {
                output = checkNotNull(contentResolver.openOutputStream(uri, "w"))
                result.success(true)
            } catch (_: Exception) {
                val cleaned = runCatching { discard() }.isSuccess
                runOnUiThread {
                    busy = false
                    result.error(if (cleaned) "open" else "abort", "无法打开文件", null)
                }
            }
        }
    }

    private fun discard() {
        val uri = document
        document = null
        val stream = output
        output = null
        try {
            stream?.close()
        } finally {
            if (uri != null) check(DocumentsContract.deleteDocument(contentResolver, uri))
        }
    }

    override fun onDestroy() {
        disk.execute { runCatching { discard() } }
        disk.shutdown()
        super.onDestroy()
    }
}
