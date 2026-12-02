package com.example.kalkulator_po
// FIX_TAP_FOLDER_V7_HITUNG — REVISI LENGKAP, cek & recek.
// Perbaikan dari V6:
// 1. HITUNG 0 PO: hitungTanggal / hitungPo di V6 dihitung dari `tampil`
//    (daftar yang SUDAH terfilter). Kalau folder tertutup, baris d/p tidak
//    masuk tampil -> hitungan 0. Di V7 hitung dari `rowsMentah` (sebelum
//    filter), disimpan ke mapTanggal / mapPo.
// 2. TAP CUMA BUKA APLIKASI: Intent ke MainActivity di V6 cuma
//    FLAG_ACTIVITY_NEW_TASK. Di V7 ditambah CLEAR_TOP | SINGLE_TOP supaya
//    onNewIntent() di MainActivity benar-benar kepanggil.
// 3. KUNCI TANGGAL SALAH SAAT PINDAH HALAMAN: kalau halaman dimulai dari
//    baris d/p (bukan k), kastamerBaris di V6 kosong -> kunci d: jadi
//    "d:|tanggal" -> tap folder tanggal tidak cocok dengan yang disimpan.
//    Di V7 kastamerBaris dihitung dulu dari baris sebelum halaman.
// Logika lain TIDAK diubah / TIDAK dihapus.

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject

class PoWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            updateAppWidget(context, appWidgetManager, appWidgetId)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ACTION_TOGGLE_FOLDER -> {
                val kunci = intent.getStringExtra(EXTRA_FOLDER) ?: return
                val prefs = context.getSharedPreferences(PREFS_BUKA, Context.MODE_PRIVATE)
                val buka = prefs.getStringSet(KEY_BUKA, emptySet())?.toMutableSet()
                    ?: mutableSetOf()
                if (!buka.add(kunci)) buka.remove(kunci)
                prefs.edit().putStringSet(KEY_BUKA, buka).apply()
                refreshSemua(context)
                return
            }
            ACTION_HALAMAN_SEBELUMNYA, ACTION_HALAMAN_BERIKUTNYA -> {
                val prefsH = context.getSharedPreferences(PREFS_BUKA, Context.MODE_PRIVATE)
                var hal = prefsH.getInt(KEY_HALAMAN, 0)
                hal = if (intent.action == ACTION_HALAMAN_SEBELUMNYA) maxOf(0, hal - 1) else hal + 1
                prefsH.edit().putInt(KEY_HALAMAN, hal).apply()
                refreshSemua(context)
                return
            }
            ACTION_BUKA_PO, ACTION_EDIT_PO, ACTION_PREVIEW_PO,
            ACTION_PDF_PO, ACTION_HAPUS_PO -> {
                val buka = Intent(context, MainActivity::class.java).apply {
                    action = intent.action
                    putExtra(EXTRA_PO_DBID, intent.getIntExtra(EXTRA_PO_DBID, -1))
                    // FIX 2: tanpa CLEAR_TOP | SINGLE_TOP, onNewIntent tidak kepanggil.
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                }
                context.startActivity(buka)
                return
            }
        }
        super.onReceive(context, intent)
        if (intent.action == AppWidgetManager.ACTION_APPWIDGET_UPDATE) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, PoWidgetProvider::class.java)
            )
            onUpdate(context, manager, ids)
        }
    }

    companion object {
        const val ACTION_TOGGLE_FOLDER = "PO_WIDGET_TOGGLE_FOLDER"
        const val ACTION_BUKA_PO = "PO_WIDGET_BUKA_PO"
        const val ACTION_EDIT_PO = "PO_WIDGET_EDIT_PO"
        const val ACTION_PREVIEW_PO = "PO_WIDGET_PREVIEW_PO"
        const val ACTION_PDF_PO = "PO_WIDGET_PDF_PO"
        const val ACTION_HAPUS_PO = "PO_WIDGET_HAPUS_PO"
        const val EXTRA_FOLDER = "folder"
        const val ACTION_HALAMAN_SEBELUMNYA = "PO_WIDGET_HALAMAN_SEBELUMNYA"
        const val ACTION_HALAMAN_BERIKUTNYA = "PO_WIDGET_HALAMAN_BERIKUTNYA"
        const val KEY_HALAMAN = "halaman"
        const val BARIS_PER_HALAMAN = 8
        const val EXTRA_PO_DBID = "po_dbid"
        const val PREFS_BUKA = "po_widget_buka"
        const val KEY_BUKA = "buka"

        fun refreshSemua(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, PoWidgetProvider::class.java)
            )
            for (id in ids) updateAppWidget(context, manager, id)
        }

        private fun klikBaris(
            context: Context,
            requestCode: Int,
            action: String,
            kunci: String?,
            dbId: Int
        ): PendingIntent {
            val isi = Intent(context, PoWidgetProvider::class.java).apply {
                this.action = action
                if (kunci != null) putExtra(EXTRA_FOLDER, kunci)
                putExtra(EXTRA_PO_DBID, dbId)
            }
            return PendingIntent.getBroadcast(
                context,
                requestCode,
                isi,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        fun updateAppWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int
        ) {
            val views = RemoteViews(context.packageName, R.layout.po_widget_layout)

            val bukaApp = PendingIntent.getActivity(
                context,
                1,
                Intent(context, MainActivity::class.java),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_header, bukaApp)

            val prefs = context.getSharedPreferences(
                "FlutterSharedPreferences", Context.MODE_PRIVATE
            )
            val mentah = prefs.getString("flutter.po_widget_data", null)
            val bukaPrefs = context.getSharedPreferences(PREFS_BUKA, Context.MODE_PRIVATE)
            val buka = bukaPrefs.getStringSet(KEY_BUKA, emptySet()) ?: emptySet()

            val tampil = JSONArray()
            var rowsMentah = JSONArray()
            if (!mentah.isNullOrEmpty()) {
                try {
                    val data = JSONObject(mentah)
                    val rows = data.optJSONArray("rows") ?: JSONArray()
                    rowsMentah = rows
                    var kastamerAktif = ""
                    var tanggalAktif = ""
                    var kastamerBuka = false
                    var tanggalBuka = false
                    for (i in 0 until rows.length()) {
                        val row = rows.optJSONObject(i) ?: continue
                        when (row.optString("t", "")) {
                            "k" -> {
                                kastamerAktif = row.optString("nama", "")
                                tanggalAktif = ""
                                kastamerBuka = buka.contains("k:$kastamerAktif")
                                tanggalBuka = false
                                tampil.put(row)
                            }
                            "d" -> {
                                tanggalAktif = row.optString("tanggal", "")
                                tanggalBuka = kastamerBuka &&
                                    buka.contains("d:$kastamerAktif|$tanggalAktif")
                                if (kastamerBuka) tampil.put(row)
                            }
                            else -> {
                                if (kastamerBuka && tanggalBuka) tampil.put(row)
                            }
                        }
                    }
                } catch (_: Exception) {
                }
            }

            // FIX 1: HITUNG dari rowsMentah (SEBELUM filter), bukan dari tampil.
            // mapTanggal: "namaKastamer" -> jumlah folder tanggal di kastamer itu.
            // mapPo: "namaKastamer|tanggal" -> jumlah PO di tanggal itu.
            val mapTanggal = mutableMapOf<String, Int>()
            val mapPo = mutableMapOf<String, Int>()
            var kastamerHitung = ""
            var tanggalHitung = ""
            for (i in 0 until rowsMentah.length()) {
                val r = rowsMentah.optJSONObject(i) ?: continue
                when (r.optString("t", "")) {
                    "k" -> {
                        kastamerHitung = r.optString("nama", "")
                        tanggalHitung = ""
                        if (!mapTanggal.containsKey(kastamerHitung)) mapTanggal[kastamerHitung] = 0
                    }
                    "d" -> {
                        tanggalHitung = r.optString("tanggal", "")
                        mapTanggal[kastamerHitung] = (mapTanggal[kastamerHitung] ?: 0) + 1
                        mapPo["$kastamerHitung|$tanggalHitung"] = 0
                    }
                    else -> {
                        val kunciPo = "$kastamerHitung|$tanggalHitung"
                        mapPo[kunciPo] = (mapPo[kunciPo] ?: 0) + 1
                    }
                }
            }

            val halamanPrefs = context.getSharedPreferences(PREFS_BUKA, Context.MODE_PRIVATE)
            var halaman = halamanPrefs.getInt(KEY_HALAMAN, 0)
            val totalHalaman = maxOf(1, (tampil.length() + BARIS_PER_HALAMAN - 1) / BARIS_PER_HALAMAN)
            if (halaman > totalHalaman - 1) {
                halaman = totalHalaman - 1
                halamanPrefs.edit().putInt(KEY_HALAMAN, halaman).apply()
            }
            if (halaman < 0) halaman = 0
            val mulai = halaman * BARIS_PER_HALAMAN
            val sampai = minOf(mulai + BARIS_PER_HALAMAN, tampil.length())

            views.removeAllViews(R.id.daftar_statis)
            val jumlah = sampai
            // FIX 3: cari kastamer terakhir SEBELUM halaman, supaya kunci
            // tanggal benar walau halaman dimulai dari baris d / p.
            var kastamerBaris = ""
            for (i in 0 until minOf(mulai, tampil.length())) {
                val rAwal = tampil.optJSONObject(i) ?: continue
                if (rAwal.optString("t", "") == "k") kastamerBaris = rAwal.optString("nama", "")
            }
            for (pos in mulai until jumlah) {
                val row = tampil.optJSONObject(pos) ?: continue
                when (row.optString("t", "")) {
                    "k" -> {
                        val nama = row.optString("nama", "")
                        kastamerBaris = nama
                        val terbuka = buka.contains("k:$nama")
                        val baris = RemoteViews(
                            context.packageName, R.layout.po_widget_row_kastamer
                        )
                        baris.setTextViewText(
                            R.id.row_kastamer_nama,
                            if (nama.isEmpty()) "kastamer" else nama
                        )
                        baris.setTextViewText(
                            R.id.row_kastamer_total,
                            "${mapTanggal[nama] ?: 0} tanggal \u2022 ${rupiah(row.optDouble("total", 0.0))}"
                        )
                        baris.setTextViewText(
                            R.id.row_kastamer_panah, if (terbuka) "\u25BC" else "\u25B6"
                        )
                        baris.setOnClickPendingIntent(
                            R.id.baris_kastamer,
                            klikBaris(context, 1000 + pos, ACTION_TOGGLE_FOLDER, "k:$nama", -1)
                        )
                        views.addView(R.id.daftar_statis, baris)
                    }
                    "d" -> {
                        val tanggal = row.optString("tanggal", "")
                        val kunci = "d:$kastamerBaris|$tanggal"
                        val terbuka = buka.contains(kunci)
                        val baris = RemoteViews(
                            context.packageName, R.layout.po_widget_row_tanggal
                        )
                        baris.setTextViewText(R.id.row_tanggal_teks, tanggal)
                        baris.setTextViewText(
                            R.id.row_tanggal_total,
                            "${mapPo["$kastamerBaris|$tanggal"] ?: 0} PO \u2022 ${rupiah(row.optDouble("total", 0.0))}"
                        )
                        baris.setTextViewText(
                            R.id.row_tanggal_panah, if (terbuka) "\u25BC" else "\u25B6"
                        )
                        baris.setOnClickPendingIntent(
                            R.id.baris_tanggal,
                            klikBaris(context, 1000 + pos, ACTION_TOGGLE_FOLDER, kunci, -1)
                        )
                        views.addView(R.id.daftar_statis, baris)
                    }
                    else -> {
                        val nomor = row.optString("nomor", "")
                        val dbId = row.optInt("dbId", -1)
                        val dicek = row.optBoolean("dicek", false)
                        val baris = RemoteViews(
                            context.packageName, R.layout.po_widget_row_po
                        )
                        baris.setTextViewText(
                            R.id.row_po_nomor,
                            if (nomor.isEmpty()) "(tanpa nomor)" else nomor
                        )
                        baris.setTextViewText(
                            R.id.row_po_sub,
                            "${row.optInt("jumlahItem", 0)} item \u2022 ${rupiah(row.optDouble("total", 0.0))}"
                        )
                        baris.setTextViewText(
                            R.id.row_po_status, if (dicek) "\u2713" else "\u25CB"
                        )
                        baris.setOnClickPendingIntent(
                            R.id.bariss_po,
                            klikBaris(context, 2000 + pos * 10, ACTION_BUKA_PO, null, dbId)
                        )
                        baris.setOnClickPendingIntent(
                            R.id.row_po_edit,
                            klikBaris(context, 2000 + pos * 10 + 1, ACTION_EDIT_PO, null, dbId)
                        )
                        baris.setOnClickPendingIntent(
                            R.id.row_po_preview,
                            klikBaris(context, 2000 + pos * 10 + 2, ACTION_PREVIEW_PO, null, dbId)
                        )
                        baris.setOnClickPendingIntent(
                            R.id.row_po_pdf,
                            klikBaris(context, 2000 + pos * 10 + 3, ACTION_PDF_PO, null, dbId)
                        )
                        baris.setOnClickPendingIntent(
                            R.id.row_po_hapus,
                            klikBaris(context, 2000 + pos * 10 + 4, ACTION_HAPUS_PO, null, dbId)
                        )
                        views.addView(R.id.daftar_statis, baris)
                    }
                }
            }

            if (totalHalaman > 1) {
                if (halaman > 0) {
                    val nav = RemoteViews(context.packageName, R.layout.po_widget_row_tanggal)
                    nav.setTextViewText(R.id.row_tanggal_teks, "\u2039 Sebelumnya")
                    nav.setTextViewText(R.id.row_tanggal_total, "Hal ${halaman + 1} dari $totalHalaman")
                    nav.setTextViewText(R.id.row_tanggal_panah, "")
                    nav.setOnClickPendingIntent(
                        R.id.baris_tanggal,
                        klikBaris(context, 3000, ACTION_HALAMAN_SEBELUMNYA, null, -1)
                    )
                    views.addView(R.id.daftar_statis, nav)
                }
                if (halaman < totalHalaman - 1) {
                    val nav = RemoteViews(context.packageName, R.layout.po_widget_row_tanggal)
                    nav.setTextViewText(R.id.row_tanggal_teks, "Berikutnya \u203A")
                    nav.setTextViewText(R.id.row_tanggal_total, "Hal ${halaman + 1} dari $totalHalaman")
                    nav.setTextViewText(R.id.row_tanggal_panah, "")
                    nav.setOnClickPendingIntent(
                        R.id.baris_tanggal,
                        klikBaris(context, 3001, ACTION_HALAMAN_BERIKUTNYA, null, -1)
                    )
                    views.addView(R.id.daftar_statis, nav)
                }
            }

            val kosong = tampil.length() == 0
            views.setViewVisibility(
                R.id.widget_kosong, if (kosong) View.VISIBLE else View.GONE
            )
            views.setViewVisibility(
                R.id.daftar_statis, if (kosong) View.GONE else View.VISIBLE
            )

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }

        private fun rupiah(v: Double): String {
            val bulat = v.toLong()
            val s = bulat.toString()
            val b = StringBuilder()
            var hitung = 0
            for (i in s.length - 1 downTo 0) {
                b.append(s[i])
                hitung++
                if (hitung == 3 && i != 0) {
                    b.append('.')
                    hitung = 0
                }
            }
            return "Rp " + b.reverse().toString()
        }
    }
}
