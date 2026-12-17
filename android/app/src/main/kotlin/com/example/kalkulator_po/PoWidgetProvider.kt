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
///
/// V18 — FILTER TANGGAL + CUSTOMER + OMSET:
/// Di bawah header ada tab filter 3 kolom: Tanggal | Customer | Omset.
/// Default tanggal = hari ini, customer = null (semua customer), jadi
/// omset awal adalah total hari ini. Tap Tanggal/Customer membuka
/// PoWidgetFilterActivity (kalender / search auto-complete) karena
/// RemoteViews widget tidak bisa menampung kolom ketik. Pilihan filter
/// disimpan PoWidgetFilter; provider dan service membaca keadaan yang
/// sama supaya label, omset, dan daftar folder selalu sinkron.
///
/// V19 — FOLDER BIRU SAJA SESUDAH FILTER:
/// Setiap filter diterapkan, semua folder ditutup. Yang tampil hanya
/// folder customer biru + totalnya. Tap satu folder biru membuka
/// detail customer itu saja (accordion); folder lain otomatis tutup.
/// Tanda panah tetap seperti semula: ▶ tertutup, ▼ terbuka.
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
        const val PREFS_V19_RAPI = "po_widget_v19_rapi"
        const val KEY_KUNCI = "kunci"
        const val KEY_AKSI = "aksi"
        const val KEY_DBID = "dbId"

        /// Gambar ulang semua widget Arsip PO dari Activity filter.
        fun refreshSemua(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, PoWidgetProvider::class.java)
            )
            PoWidgetProvider().onUpdate(context, manager, ids)
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        // V20: hari berganti -> filter kembali ke default
        // (Hari ini + semua customer), folder tertutup rapi.
        if (PoWidgetFilter.hariBerganti(context)) {
            PoWidgetFilter.resetDefault(context)
            context.getSharedPreferences(PREFS_BUKA, Context.MODE_PRIVATE)
                .edit()
                .putStringSet(PREFS_BUKA, emptySet())
                .putBoolean(PREFS_V19_RAPI, true)
                .apply()
        }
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

            // V18: tab filter di bawah header. Omset otomatis mengikuti
            // tanggal saja, customer saja, atau tanggal + customer.
            val rows = PoWidgetFilter.readRows(context)
            val filter = PoWidgetFilter.read(context)
            val hasil = PoWidgetFilter.filteredPo(rows, filter)
            views.setTextViewText(
                R.id.filter_tanggal_nilai,
                PoWidgetFilter.dateLabel(filter)
            )
            views.setTextViewText(
                R.id.filter_customer_nilai,
                filter.customer ?: "Semua"
            )
            views.setTextViewText(
                R.id.filter_omset_nilai,
                "Rp ${PoWidgetFilter.formatRibuan(hasil.sumOf { it.optDouble("total", 0.0) })}"
            )
            views.setTextViewText(
                R.id.widget_kosong,
                if (rows.none { it.optString("t") == "p" }) {
                    "Belum ada PO."
                } else {
                    "Tidak ada PO pada filter ini."
                }
            )

            // V19: sekali sesudah update, tutup semua folder yang
            // sebelumnya dibuka otomatis oleh V18. Sesudah itu keadaan
            // buka/tutup manual user dihormati pada refresh biasa.
            val prefsBuka = context.getSharedPreferences(PREFS_BUKA, Context.MODE_PRIVATE)
            if (!prefsBuka.getBoolean(PREFS_V19_RAPI, false)) {
                prefsBuka.edit()
                    .putStringSet(PREFS_BUKA, emptySet())
                    .putBoolean(PREFS_V19_RAPI, true)
                    .apply()
            }

            // Tap Tanggal -> popup kalender. Tap Customer -> popup
            // search auto-complete. Request code + data URI dibedakan
            // supaya PendingIntent tidak tertukar (extras saja tidak
            // cukup membedakan PendingIntent).
            fun filterPendingIntent(mode: String, requestCode: Int): PendingIntent {
                val intent = Intent(context, PoWidgetFilterActivity::class.java).apply {
                    putExtra(PoWidgetFilterActivity.EXTRA_MODE, mode)
                    data = Uri.parse("po-widget-filter://$mode")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                return PendingIntent.getActivity(
                    context,
                    requestCode,
                    intent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
            }
            views.setOnClickPendingIntent(
                R.id.filter_tanggal,
                filterPendingIntent(PoWidgetFilterActivity.MODE_DATE, 9201)
            )
            views.setOnClickPendingIntent(
                R.id.filter_customer,
                filterPendingIntent(PoWidgetFilterActivity.MODE_CUSTOMER, 9202)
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

        // V19 tap folder = accordion rapi:
        // - Folder biru dibuka: folder customer lain otomatis tutup.
        //   Kalau customer itu hanya punya satu tanggal hasil filter,
        //   tanggalnya sekalian dibuka supaya PO langsung terlihat.
        //   Kalau tanggalnya banyak, yang tampil folder kuningnya dulu.
        // - Folder kuning dibuka: tanggal lain customer yang sama tutup.
        // Tanda panah tidak diubah: ▶ tertutup, ▼ terbuka.
        if (!kunci.isNullOrEmpty()) {
            val prefs = context.getSharedPreferences(PREFS_BUKA, Context.MODE_PRIVATE)
            val buka = prefs.getStringSet(PREFS_BUKA, emptySet())?.toMutableSet()
                ?: mutableSetOf()
            if (buka.contains(kunci)) {
                buka.remove(kunci)
                if (kunci.startsWith("k:")) {
                    val customer = kunci.removePrefix("k:")
                    buka.removeAll { it.startsWith("d:$customer|") }
                }
            } else if (kunci.startsWith("k:")) {
                val customer = kunci.removePrefix("k:")
                buka.clear()
                buka.add(kunci)
                val rows = PoWidgetFilter.readRows(context)
                val filter = PoWidgetFilter.read(context)
                val tanggalHasil = PoWidgetFilter.filteredPo(rows, filter)
                    .filter { it.optString("pelanggan") == customer }
                    .map { it.optString("tanggal") }
                    .distinct()
                if (tanggalHasil.size == 1) {
                    buka.add("d:$customer|${tanggalHasil.first()}")
                }
            } else if (kunci.startsWith("d:")) {
                val customer = kunci.removePrefix("d:").substringBefore("|")
                buka.removeAll { it.startsWith("d:$customer|") }
                buka.add("k:$customer")
                buka.add(kunci)
            } else {
                buka.add(kunci)
            }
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

}
