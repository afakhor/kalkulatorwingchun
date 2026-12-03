package com.example.kalkulator_po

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

    companion object {
        const val ACTION_BUKA_PO = "PO_WIDGET_BUKA_PO"
        const val ACTION_CEK_PO = "PO_WIDGET_CEK_PO"
        const val ACTION_EDIT_PO = "PO_WIDGET_EDIT_PO"
        const val ACTION_PREVIEW_PO = "PO_WIDGET_PREVIEW_PO"
        const val ACTION_PDF_PO = "PO_WIDGET_PDF_PO"
        const val ACTION_HAPUS_PO = "PO_WIDGET_HAPUS_PO"
        const val ACTION_KLIK_BARIS = "PO_WIDGET_KLIK_BARIS"
        const val ACTION_HALAMAN_SEBELUMNYA = "PO_WIDGET_HALAMAN_SEBELUMNYA"
        const val ACTION_HALAMAN_BERIKUTNYA = "PO_WIDGET_HALAMAN_BERIKUTNYA"

        const val PREFS_BUKA = "po_widget_buka"
        const val PREFS_HAL = "po_widget_hal"

        const val KEY_KUNCI = "kunci"
        const val KEY_AKSI = "aksi"
        const val KEY_DBID = "dbId"

        const val PER_HALAMAN = 8
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (widgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.po_widget_layout)

            // Header hanya membuka aplikasi.
            val bukaApp = PendingIntent.getActivity(
                context,
                1,
                Intent(context, MainActivity::class.java),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_header, bukaApp)

            val rows = bacaRows(context)
            val totalSemua = rows.fold(0.0) { acc, r ->
                acc + if (r.optString("t") == "p") r.optDouble("total", 0.0) else 0.0
            }
            val jumlahPo = rows.count { it.optString("t") == "p" }

            views.setTextViewText(R.id.widget_jumlah, "$jumlahPo PO")
            views.setTextViewText(R.id.widget_total, "Total Rp ${formatRibuan(totalSemua)}")

            val prefs = context.getSharedPreferences(PREFS_BUKA, Context.MODE_PRIVATE)
            val buka = prefs.getStringSet(PREFS_BUKA, emptySet()) ?: emptySet()
            val halMentah = prefs.getInt(PREFS_HAL, 0)

            views.removeAllViews(R.id.daftar_statis)

            val terlihat = barisTerlihat(rows, buka)
            val totalHalaman = ((terlihat.size + PER_HALAMAN - 1) / PER_HALAMAN).coerceAtLeast(1)
            val hal = halMentah.coerceIn(0, totalHalaman - 1)
            if (hal != halMentah) {
                prefs.edit().putInt(PREFS_HAL, hal).apply()
            }

            val mulai = hal * PER_HALAMAN
            val sampai = minOf(mulai + PER_HALAMAN, terlihat.size)
            for (i in mulai until sampai) {
                val row = terlihat[i]
                when (row.optString("t")) {
                    "k" -> views.addView(R.id.daftar_statis, barisKastamer(context, row, buka))
                    "d" -> views.addView(R.id.daftar_statis, barisTanggal(context, row, buka))
                    "p" -> views.addView(R.id.daftar_statis, barisPo(context, row))
                }
            }

            val tampil = sampai - mulai
            views.setViewVisibility(
                R.id.widget_kosong,
                if (tampil == 0) View.VISIBLE else View.GONE
            )

            views.setViewVisibility(
                R.id.widget_paginasi,
                if (totalHalaman > 1) View.VISIBLE else View.GONE
            )
            views.setTextViewText(R.id.widget_halaman, "Hal ${hal + 1} / $totalHalaman")

            val klikSebelumnya = PendingIntent.getBroadcast(
                context,
                9001,
                Intent(context, PoWidgetProvider::class.java).apply {
                    action = ACTION_HALAMAN_SEBELUMNYA
                },
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            val klikBerikutnya = PendingIntent.getBroadcast(
                context,
                9002,
                Intent(context, PoWidgetProvider::class.java).apply {
                    action = ACTION_HALAMAN_BERIKUTNYA
                },
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.btn_sebelumnya, klikSebelumnya)
            views.setOnClickPendingIntent(R.id.btn_berikutnya, klikBerikutnya)

            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    private fun barisKastamer(
        context: Context,
        row: JSONObject,
        buka: Set<String>
    ): RemoteViews {
        val nama = row.optString("nama", "kastamer")
        val terbuka = buka.contains("k:$nama")
        val jumlahTanggal = row.optInt("jumlahTanggal", 0)
        val views = RemoteViews(context.packageName, R.layout.po_widget_row_kastamer)

        views.setTextViewText(R.id.row_kastamer_nama, "$nama • $jumlahTanggal tanggal")
        views.setTextViewText(R.id.row_kastamer_total, "Rp ${formatRibuan(row.optDouble("total", 0.0))}")
        views.setTextViewText(R.id.row_kastamer_panah, if (terbuka) "▼" else "▶")
        views.setOnClickPendingIntent(
            R.id.baris_kastamer,
            klikBaris(context, ACTION_KLIK_BARIS, "k:$nama", -1)
        )
        return views
    }

    private fun barisTanggal(
        context: Context,
        row: JSONObject,
        buka: Set<String>
    ): RemoteViews {
        val tanggal = row.optString("tanggal", "")
        val nama = row.optString("nama", "kastamer")
        val terbuka = buka.contains("d:$nama|$tanggal")
        val jumlahPo = row.optInt("jumlahPo", 0)
        val views = RemoteViews(context.packageName, R.layout.po_widget_row_tanggal)

        views.setTextViewText(R.id.row_tanggal_teks, "$tanggal • $jumlahPo PO")
        views.setTextViewText(R.id.row_tanggal_total, "Rp ${formatRibuan(row.optDouble("total", 0.0))}")
        views.setTextViewText(R.id.row_tanggal_panah, if (terbuka) "▼" else "▶")
        views.setOnClickPendingIntent(
            R.id.baris_tanggal,
            klikBaris(context, ACTION_KLIK_BARIS, "d:$nama|$tanggal", -1)
        )
        return views
    }

    private fun barisPo(context: Context, row: JSONObject): RemoteViews {
        val nomor = row.optString("nomor", "")
        val pelanggan = row.optString("pelanggan", "kastamer")
        val total = row.optDouble("total", 0.0)
        val jumlahItem = row.optInt("jumlahItem", 0)
        val dicek = when (val v = row.opt("dicek")) {
            is Boolean -> v
            is Number -> v.toInt() != 0
            is String -> v == "1" || v.equals("true", ignoreCase = true)
            else -> false
        }
        val dbId = row.optInt("dbId", -1)
        val views = RemoteViews(context.packageName, R.layout.po_widget_row_po)

        views.setTextViewText(R.id.row_po_nomor, if (nomor.isEmpty()) "(tanpa nomor)" else nomor)
        views.setTextViewText(R.id.row_po_pelanggan, pelanggan)
        views.setTextViewText(R.id.row_po_sub, "$jumlahItem item • Rp ${formatRibuan(total)}")
        views.setImageViewResource(
            R.id.btn_po_cek,
            if (dicek) R.drawable.ic_po_cek_on else R.drawable.ic_po_cek_off
        )

        // Area teks/latar baris PO (lingkaran biru selain ikon kuning) TIDAK bisa di-tap.
        // Hanya ikon yang memiliki PendingIntent masing-masing:
        views.setOnClickPendingIntent(
            R.id.btn_po_cek,
            klikBaris(context, ACTION_CEK_PO, null, dbId)
        )
        views.setOnClickPendingIntent(
            R.id.btn_po_edit,
            klikBaris(context, ACTION_EDIT_PO, null, dbId)
        )
        views.setOnClickPendingIntent(
            R.id.btn_po_preview,
            klikBaris(context, ACTION_PREVIEW_PO, null, dbId)
        )
        views.setOnClickPendingIntent(
            R.id.btn_po_pdf,
            klikBaris(context, ACTION_PDF_PO, null, dbId)
        )
        views.setOnClickPendingIntent(
            R.id.btn_po_hapus,
            klikBaris(context, ACTION_HAPUS_PO, null, dbId)
        )
        return views
    }

    private fun klikBaris(
        context: Context,
        aksi: String,
        kunci: String?,
        dbId: Int
    ): PendingIntent {
        val intent = Intent(context, PoWidgetProvider::class.java).apply {
            action = ACTION_KLIK_BARIS
            putExtra(KEY_AKSI, aksi)
            putExtra(KEY_KUNCI, kunci)
            putExtra(KEY_DBID, dbId)
        }
        val kode = (aksi.hashCode() * 31 + dbId * 17 + (kunci?.hashCode() ?: 0)) and 0x7FFFFFFF
        return PendingIntent.getBroadcast(
            context,
            kode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        val prefs = context.getSharedPreferences(PREFS_BUKA, Context.MODE_PRIVATE)

        if (intent.action == ACTION_HALAMAN_SEBELUMNYA ||
            intent.action == ACTION_HALAMAN_BERIKUTNYA
        ) {
            val hal = prefs.getInt(PREFS_HAL, 0)
            val buka = prefs.getStringSet(PREFS_BUKA, emptySet()) ?: emptySet()
            val totalHalaman = ((barisTerlihat(
                bacaRows(context),
                buka
            ).size + PER_HALAMAN - 1) / PER_HALAMAN).coerceAtLeast(1)
            val baru = if (intent.action == ACTION_HALAMAN_SEBELUMNYA) {
                maxOf(0, hal - 1)
            } else {
                minOf(hal + 1, totalHalaman - 1)
            }
            prefs.edit().putInt(PREFS_HAL, baru).apply()
            refreshSemua(context)
            return
        }

        if (intent.action != ACTION_KLIK_BARIS) return
        val aksi = intent.getStringExtra(KEY_AKSI) ?: return
        val kunci = intent.getStringExtra(KEY_KUNCI)
        val dbId = intent.getIntExtra(KEY_DBID, -1)

        // Tap folder: buka/tutup folder saja, tetap di tempat.
        if (kunci != null) {
            val buka = prefs.getStringSet(PREFS_BUKA, emptySet())?.toMutableSet()
                ?: mutableSetOf()
            if (buka.contains(kunci)) buka.remove(kunci) else buka.add(kunci)
            prefs.edit().putStringSet(PREFS_BUKA, buka).apply()
            refreshSemua(context)
            return
        }

        // Tap ikon PO: tulis dbId + namaAksi lalu buka MainActivity.
        if (dbId >= 0) {
            val namaAksi = when (aksi) {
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

            context.startActivity(
                Intent(context, MainActivity::class.java).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
            )
        }
    }

    private fun barisTerlihat(
        rows: List<JSONObject>,
        buka: Set<String>
    ): List<JSONObject> {
        val hasil = mutableListOf<JSONObject>()
        var kastamerAktif: String? = null
        var tanggalAktif: String? = null

        for (row in rows) {
            when (row.optString("t")) {
                "k" -> {
                    val nama = row.optString("nama", "")
                    kastamerAktif = if (nama.isNotEmpty() && buka.contains("k:$nama")) nama else null
                    tanggalAktif = null
                    if (nama.isNotEmpty()) hasil.add(row)
                }
                "d" -> {
                    val nama = row.optString("nama", "")
                    val tanggal = row.optString("tanggal", "")
                    if (kastamerAktif != null && nama == kastamerAktif && tanggal.isNotEmpty()) {
                        hasil.add(row)
                        tanggalAktif = if (buka.contains("d:$nama|$tanggal")) tanggal else null
                    } else {
                        tanggalAktif = null
                    }
                }
                "p" -> {
                    val pelanggan = row.optString("pelanggan", "")
                    val tanggal = row.optString("tanggal", "")
                    if (kastamerAktif != null &&
                        tanggalAktif != null &&
                        pelanggan == kastamerAktif &&
                        tanggal == tanggalAktif
                    ) {
                        hasil.add(row)
                    }
                }
            }
        }
        return hasil
    }

    private fun refreshSemua(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val ids = manager.getAppWidgetIds(
            ComponentName(context, PoWidgetProvider::class.java)
        )
        val update = Intent(AppWidgetManager.ACTION_APPWIDGET_UPDATE).apply {
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
        }
        context.sendBroadcast(update)
    }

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
