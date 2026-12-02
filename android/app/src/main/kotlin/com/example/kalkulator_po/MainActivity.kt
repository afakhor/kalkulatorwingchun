package com.example.kalkulator_po
// FIX_TAP_FOLDER_V4_AKSI_HANGAT — file ini yang bikin folder bisa ditap. Kalau baris ini tidak ada di filemu, berarti file LAMA yang masih kepasang.

import android.content.Context
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    // MethodChannel 'po_widget': Flutter memanggil 'update' sesudah menulis
    // snapshot arsip PO, supaya widget langsung refresh tanpa menunggu
    // updatePeriodMillis 30 menit.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "po_widget")
            .setMethodCallHandler { call, result ->
                if (call.method == "update") {
                    val manager =
                        android.appwidget.AppWidgetManager.getInstance(this)
                    val ids = manager.getAppWidgetIds(
                        android.content.ComponentName(
                            this, PoWidgetProvider::class.java
                        )
                    )
                    val update = Intent(
                        android.appwidget.AppWidgetManager.ACTION_APPWIDGET_UPDATE
                    ).apply {
                        putExtra(
                            android.appwidget.AppWidgetManager.EXTRA_APPWIDGET_IDS,
                            ids
                        )
                    }
                    sendBroadcast(update)
                    result.success(true)
                } else {
                    result.notImplemented()
                }
            }
        // Intent yang membuka aplikasi (cold start) juga bisa membawa po_dbid.
        simpanPoDariIntent(intent)
        // Cold start: Dart juga diberitahu lewat MethodChannel, jadi tap ikon
        // diproses walau _cekPoDariWidget di initState belum sempat jalan.
        // Aman dari ganda: ambilPoDibuka() menghapus key sesudah dibaca sekali.
        kirimTapKeDart()
    }

    // Tap PO di widget saat aplikasi sudah jalan (launchMode singleTop).
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        simpanPoDariIntent(intent)
        // Warm start (aplikasi sudah jalan di belakang): initState TIDAK
        // jalan lagi, jadi tanpa ketukan ini tap ikon cuma membawa aplikasi
        // ke depan tanpa memproses aksi edit/preview/pdf/hapus.
        kirimTapKeDart()
    }

    // Ketuk Dart supaya _cekPoDariWidget jalan lagi dan memproses aksi
    // dari widget. Dart membaca dbId + aksi dari SharedPreferences.
    private fun kirimTapKeDart() {
        try {
            flutterEngine?.let { engine ->
                MethodChannel(engine.dartExecutor.binaryMessenger, "po_widget")
                    .invokeMethod("po_widget_tap", null)
            }
        } catch (_: Exception) {
            // Engine belum siap (cold start sangat awal) -> Dart tetap
            // membaca dari SharedPreferences lewat _cekPoDariWidget di initState.
        }
    }

    // dbId + aksi PO yang di-tap ditulis ke SharedPreferences key
    // 'flutter.po_widget_buka_dbid' dan 'flutter.po_widget_aksi',
    // dibaca sekali oleh Dart (PoHomescreenSync.ambilPoDibuka /
    // ambilAksiDibuka) lalu dihapus.
    private fun simpanPoDariIntent(intent: Intent?) {
        val dbId = intent?.getIntExtra("po_dbid", -1) ?: -1
        if (dbId >= 0) {
            // Aksi tombol widget: buka (tap baris) / edit / preview / pdf / hapus.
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
