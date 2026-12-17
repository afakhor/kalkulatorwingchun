package com.example.kalkulator_po

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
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
                if (call.method == "reset_filter") {
                    // V20: tombol OFF -> widget kembali ke default
                    // (Hari ini + semua customer), folder tertutup.
                    PoWidgetFilter.resetDefault(this)
                    getSharedPreferences(PoWidgetProvider.PREFS_BUKA, Context.MODE_PRIVATE)
                        .edit()
                        .putStringSet(PoWidgetProvider.PREFS_BUKA, emptySet())
                        .putBoolean(PoWidgetProvider.PREFS_V19_RAPI, true)
                        .apply()
                    PoWidgetProvider.refreshSemua(this)
                    result.success(true)
                } else if (call.method == "update") {
                    val manager = AppWidgetManager.getInstance(this)
                    val ids = manager.getAppWidgetIds(
                        ComponentName(this, PoWidgetProvider::class.java)
                    )
                    val update = Intent(AppWidgetManager.ACTION_APPWIDGET_UPDATE).apply {
                        putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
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
            // Engine belum siap pada cold start awal; Dart akan membaca saat initState/resume.
        }
    }

    private fun simpanPoDariIntent(intent: Intent?) {
        if (intent == null) return

        var dbId = intent.getIntExtra("dbId", -1)
        var aksi = intent.getStringExtra("aksi")

        if (dbId < 0) dbId = intent.getIntExtra("po_dbid", -1)
        if (aksi == null) {
            aksi = when (intent.action) {
                "PO_WIDGET_EDIT_PO" -> "edit"
                "PO_WIDGET_PREVIEW_PO" -> "preview"
                "PO_WIDGET_PDF_PO" -> "pdf"
                "PO_WIDGET_HAPUS_PO" -> "hapus"
                "PO_WIDGET_CEK_PO" -> "cek"
                else -> "buka"
            }
        }

        // Tap launcher biasa tanpa dbId tidak menyentuh SharedPreferences.
        if (dbId < 0) return

        getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            .edit()
            .putInt("flutter.po_widget_buka_dbid", dbId)
            .putString("flutter.po_widget_aksi", aksi)
            .apply()
    }
}
