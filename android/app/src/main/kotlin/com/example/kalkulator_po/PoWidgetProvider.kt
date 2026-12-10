package com.example.kalkulator_po

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject

/// Provider homescreen widget Arsip PO.
///
/// V17 — WIDGET BISA DI-SCROLL (2026-12-10):
///
/// Dulu (V10–V16) baris ditempel satu-satu pakai addView ke LinearLayout
/// 'daftar_statis'. LinearLayout di widget TIDAK BISA di-scroll, jadi baris
/// yang lewat tinggi widget terpotong, dan ada tombol halaman < >.
///
/// Sekarang daftarnya ListView 'daftar_list' (po_widget_layout.xml) yang
/// diisi PoWidgetService (RemoteViewsFactory). ListView di widget bisa
/// di-scroll jempol. Kenapa V9 dulu gagal: V9 sudah pakai setRemoteAdapter,
/// tapi ke LinearLayout biasa (bukan ListView) -> widget putih kosong. V17
/// membetulkan akarnya: layout-nya memang ListView.
///
/// Klik di ListView widget wajib lewat 2 bagian:
///  1. setPendingIntentTemplate (di sini) = "amplop" broadcast ke provider.
///  2. setOnClickFillInIntent (di PoWidgetService) = isi amplop per baris:
///     aksi + kunci folder / dbId PO.
/// onReceive di bawah tetap sama seperti V10: toggle folder atau teruskan
/// aksi PO ke Dart lewat SharedPreferences.
class PoWidgetProvider : AppWidgetProvider() {

    companion object {
        const val ACTION_BUKA_PO = "PO_WIDGET_BUKA_PO"
        const val ACTION_CEK_PO = "PO_WIDGET_CEK_PO"
        const val ACTION_EDIT_PO = "PO_WIDGET_EDIT_PO"
        const val ACTION_PREVIEW_PO = "PO_WIDGET_PREVIEW_PO"
        const val ACTION_PDF_PO = "PO_WIDGET_PDF_PO"
        const val ACTION_HAPUS_PO = "PO_WIDGET_HAPUS_PO"
        const val ACTION_KLIK_BARIS = "PO_WIDGET_KLIK_BARIS"
        const val PREFS_BUKA = "po_widget_buka"
        const val KEY_KUNCI = "kunci"
        const val KEY_AKSI = "aksi"
        const val KEY_DBID = "dbId"
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (widgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.po_widget_layout)

            // Tap header -> buka aplikasi. CLEAR_TOP + SINGLE_TOP: kalau
            // aplikasi sudah jalan, task lama dibawa ke depan + onNewIntent,
            // bukan bikin task baru (biar di recent-apps tidak jadi 2 kartu).
            val bukaApp = PendingIntent.getActivity(
                context,
                1,
                Intent(context, MainActivity::class.java).apply {
                    addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP
                    )
                },
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_header, bukaApp)

            // Ringkasan atas: jumlah PO + total semua PO.
            val rows = bacaRows(context)
            val totalSemua = rows.fold(0.0) { acc, r ->
                acc + if (r.optString("t") == "p") r.optDouble("total", 0.0) else 0.0
            }
            val jumlahPo = rows.count { it.optString("t") == "p" }
            views.setTextViewText(R.id.widget_jumlah, "$jumlahPo PO")
            views.setTextViewText(
                R.id.widget_total,
                "Total Rp ${formatRibuan(totalSemua)}"
            )

            // V17: sambungkan ListView ke PoWidgetService. data URI dibuat
            // unik per widget supaya Android tidak mencampur 2 widget.
            val servis = Intent(context, PoWidgetService::class.java).apply {
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
            }
            servis.data = Uri.parse(servis.toUri(Intent.URI_INTENT_SCHEME))
            @Suppress("DEPRECATION")
            views.setRemoteAdapter(R.id.daftar_list, servis)
            // Kalau tidak ada baris sama sekali, tampilkan "Belum ada PO."
            views.setEmptyView(R.id.daftar_list, R.id.widget_kosong)

            // Amplop klik untuk SEMUA baris (diisi per baris oleh service).
            // Wajib MUTABLE: Android perlu menempelkan isi per baris ke sini.
            val flagTemplate = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val template = PendingIntent.getBroadcast(
                context,
                9100 + widgetId,
                Intent(context, PoWidgetProvider::class.java).apply {
                    action = ACTION_KLIK_BARIS
                },
                flagTemplate
            )
            views.setPendingIntentTemplate(R.id.daftar_list, template)

            appWidgetManager.updateAppWidget(widgetId, views)
        }
        // Minta service membaca ulang data (folder buka/tutup, PO baru).
        @Suppress("DEPRECATION")
        appWidgetManager.notifyAppWidgetViewDataChanged(appWidgetIds, R.id.daftar_list)
    }

    // ===== Terima tap: toggle folder / teruskan aksi PO =====
    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action != ACTION_KLIK_BARIS) return
        val aksi = intent.getStringExtra(KEY_AKSI) ?: return
        val kunci = intent.getStringExtra(KEY_KUNCI)
        val dbId = intent.getIntExtra(KEY_DBID, -1)

        // Tap folder: toggle buka/tutup folder itu saja, tetap di tempat.
        if (!kunci.isNullOrEmpty()) {
            val prefs = context.getSharedPreferences(PREFS_BUKA, Context.MODE_PRIVATE)
            val buka = prefs.getStringSet(PREFS_BUKA, emptySet())?.toMutableSet()
                ?: mutableSetOf()
            if (buka.contains(kunci)) buka.remove(kunci) else buka.add(kunci)
            prefs.edit().putStringSet(PREFS_BUKA, buka).apply()
            refreshSemua(context)
            return
        }

        // Tap PO: tulis dbId + aksi untuk dibaca Dart sekali, lalu buka app.
        if (dbId >= 0) {
            val namaAksi = when (aksi) {
                ACTION_BUKA_PO -> "buka"
                ACTION_CEK_PO -> "cek"
                ACTION_EDIT_PO -> "edit"
                ACTION_PREVIEW_PO -> "preview"
                ACTION_PDF_PO -> "pdf"
                ACTION_HAPUS_PO -> "hapus"
                else -> "buka"
            }
            context.getSharedPreferences(
                "FlutterSharedPreferences",
                Context.MODE_PRIVATE
            ).edit()
                .putInt("flutter.po_widget_buka_dbid", dbId)
                .putString("flutter.po_widget_aksi", namaAksi)
                .apply()
            // NEW_TASK wajib (dari BroadcastReceiver). CLEAR_TOP + SINGLE_TOP:
            // kalau aplikasi sudah jalan, task lama dibawa ke depan + onNewIntent,
            // bukan bikin task baru (biar di recent-apps tidak jadi 2 kartu).
            context.startActivity(
                Intent(context, MainActivity::class.java).apply {
                    addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP
                    )
                }
            )
        }
    }

    // Gambar ulang semua widget Arsip PO (onUpdate -> data dibaca ulang).
    private fun refreshSemua(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val ids = manager.getAppWidgetIds(
            ComponentName(context, PoWidgetProvider::class.java)
        )
        onUpdate(context, manager, ids)
    }

    // Baca snapshot arsip PO yang ditulis PoHomescreenSync.simpan() di Dart:
    // file 'FlutterSharedPreferences', key 'flutter.po_widget_data'.
    private fun bacaRows(context: Context): List<JSONObject> {
        return try {
            val prefs = context.getSharedPreferences(
                "FlutterSharedPreferences",
                Context.MODE_PRIVATE
            )
            val json = prefs.getString("flutter.po_widget_data", null) ?: return emptyList()
            val obj = JSONObject(json)
            val arr = obj.optJSONArray("rows") ?: JSONArray()
            List(arr.length()) { i -> arr.getJSONObject(i) }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun formatRibuan(nilai: Double): String {
        val bulat = nilai.toLong()
        val teks = bulat.toString()
        val hasil = StringBuilder()
        var hitung = 0
        for (i in teks.length - 1 downTo 0) {
            hasil.insert(0, teks[i])
            hitung++
            if (hitung % 3 == 0 && i > 0) hasil.insert(0, '.')
        }
        return hasil.toString()
    }
}
