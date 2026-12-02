package com.example.kalkulator_po
// FIX_TAP_FOLDER_V4_AKSI_HANGAT — file ini yang bikin folder bisa ditap. Kalau baris ini tidak ada di filemu, berarti file LAMA yang masih kepasang.
// FIX V4.1: simpanPoDariIntent dipanggil di onNewIntent + configureFlutterEngine (sudah ada),
// ditambah FLAG CLEAR_TOP|SINGLE_TOP di Provider supaya onNewIntent benar-benar kepanggil,
// bukan buka MainActivity baru yang initState-nya belum siap.

import android.content.Context
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "po_widget")
            .setMethodCallHandler { call, result ->
                if (call.method == "update") {
                    val manager = android.appwidget.AppWidgetManager.getInstance(this)
                    val ids = manager.getAppWidgetIds(
                        android.content.ComponentName(this, PoWidgetProvider::class.java)
                    )
                    val update = Intent(android.appwidget.AppWidgetManager.ACTION_APPWIDGET_UPDATE).apply {
                        putExtra(android.appwidget.AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
                    }
                    sendBroadcast(update)
                    result.success(true)
                } else {
                    result.notImplemented()
                }
            }
        simpanPoDariIntent(intent)
        kirimTapKeDart()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        simpanPoDariIntent(intent)
        kirimTapKeDart()
    }

    private fun kirimTapKeDart() {
        try {
            flutterEngine?.let { engine ->
                MethodChannel(engine.dartExecutor.binaryMessenger, "po_widget")
                    .invokeMethod("po_widget_tap", null)
            }
        } catch (_: Exception) {
        }
    }

    private fun simpanPoDariIntent(intent: Intent?) {
        val dbId = intent?.getIntExtra("po_dbid", -1) ?: -1
        if (dbId >= 0) {
            val aksi = when (intent?.action) {
                "PO_WIDGET_EDIT_PO" -> "edit"
                "PO_WIDGET_PREVIEW_PO" -> "preview"
                "PO_WIDGET_PDF_PO" -> "pdf"
                "PO_WIDGET_HAPUS_PO" -> "hapus"
                else -> "buka"
            }
            getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .edit()
                .putInt("flutter.po_widget_buka_dbid", dbId)
                .putString("flutter.po_widget_aksi", aksi)
                .apply()
        }
    }
}
