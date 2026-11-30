package com.example.kalkulator_po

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
    }

    // Tap PO di widget saat aplikasi sudah jalan (launchMode singleTop).
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        simpanPoDariIntent(intent)
    }

    // dbId PO yang di-tap ditulis ke SharedPreferences key
    // 'flutter.po_widget_buka_dbid', dibaca sekali oleh Dart
    // (PoHomescreenSync.ambilPoDibuka) lalu dihapus.
    private fun simpanPoDariIntent(intent: Intent?) {
        val dbId = intent?.getIntExtra("po_dbid", -1) ?: -1
        if (dbId >= 0) {
            getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .edit()
                .putInt("flutter.po_widget_buka_dbid", dbId)
                .apply()
        }
    }
}
