package com.example.kalkulator_po // SAMA dengan MainActivity.kt / applicationId
// FIX_TAP_FOLDER_V3 — file ini yang bikin folder bisa ditap. Kalau baris ini tidak ada di filemu, berarti file LAMA yang masih kepasang.

import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import org.json.JSONArray
import org.json.JSONObject

/// Service daftar PO untuk homescreen widget.
/// Membaca snapshot JSON yang ditulis Flutter (PoHomescreenSync.simpan)
/// dari file SharedPreferences 'FlutterSharedPreferences',
/// key 'flutter.po_widget_data' (prefix 'flutter.' ditambahkan plugin
/// shared_preferences secara otomatis).
///
/// BUKA-TUTUP folder seperti arsip in-app: factory hanya menampilkan baris
/// yang induknya terbuka. State buka dibaca dari SharedPreferences
/// 'po_widget_buka' (StringSet 'buka'): 'k:<nama kastamer>' dan
/// 'd:<kastamer>|<tanggal>'. Default: semua tertutup.
class PoWidgetService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory {
        return PoWidgetFactory(applicationContext)
    }
}

private class PoWidgetFactory(
    private val context: Context
) : RemoteViewsService.RemoteViewsFactory {

    // Baris yang DITAMPILKAN sesudah filter buka-tutup (bukan semua rows).
    private var tampil: JSONArray = JSONArray()
    private var jumlahPo = 0
    private var totalSemua = 0.0

    override fun onCreate() = Unit

    override fun onDataSetChanged() {
        // Dipanggil tiap provider refresh: baca ulang snapshot + state buka.
        val prefs = context.getSharedPreferences(
            "FlutterSharedPreferences", Context.MODE_PRIVATE
        )
        val mentah = prefs.getString("flutter.po_widget_data", null)
        val bukaPrefs = context.getSharedPreferences(
            PoWidgetProvider.PREFS_BUKA, Context.MODE_PRIVATE
        )
        val buka = bukaPrefs.getStringSet(PoWidgetProvider.KEY_BUKA, emptySet())
            ?: emptySet()
        if (mentah.isNullOrEmpty()) {
            tampil = JSONArray()
            jumlahPo = 0
            totalSemua = 0.0
            return
        }
        try {
            val data = JSONObject(mentah)
            jumlahPo = data.optInt("jumlahPo", 0)
            totalSemua = data.optDouble("totalSemua", 0.0)
            val rows = data.optJSONArray("rows") ?: JSONArray()
            // Filter: 'k' selalu tampil; 'd' hanya kalau kastamernya buka;
            // 'p' hanya kalau kastamer DAN tanggalnya buka. Baris Dart
            // berurutan k -> d -> p, jadi induk dilacak dari baris sebelumnya.
            val hasil = JSONArray()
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
                        hasil.put(row)
                    }
                    "d" -> {
                        tanggalAktif = row.optString("tanggal", "")
                        tanggalBuka = kastamerBuka &&
                            buka.contains("d:$kastamerAktif|$tanggalAktif")
                        if (kastamerBuka) hasil.put(row)
                    }
                    else -> {
                        if (kastamerBuka && tanggalBuka) hasil.put(row)
                    }
                }
            }
            tampil = hasil
        } catch (_: Exception) {
            tampil = JSONArray()
            jumlahPo = 0
            totalSemua = 0.0
        }
    }

    override fun onDestroy() {
        tampil = JSONArray()
    }

    override fun getCount(): Int = tampil.length()

    override fun getViewAt(position: Int): RemoteViews {
        val row = tampil.optJSONObject(position) ?: JSONObject()
        return when (row.optString("t", "")) {
            "k" -> {
                // Folder kastamer: tap = buka/tutup.
                val nama = row.optString("nama", "")
                val buka = isBuka("k:$nama")
                val views = RemoteViews(
                    context.packageName, R.layout.po_widget_row_kastamer
                )
                views.setTextViewText(R.id.row_kastamer_nama, nama)
                views.setTextViewText(
                    R.id.row_kastamer_total, rupiah(row.optDouble("total", 0.0))
                )
                views.setTextViewText(
                    R.id.row_kastamer_panah, if (buka) "\u25BC" else "\u25B6"
                )
                val fill = Intent().apply {
                    action = PoWidgetProvider.ACTION_TOGGLE_FOLDER
                    putExtra(PoWidgetProvider.EXTRA_FOLDER, "k:$nama")
                }
                views.setOnClickFillInIntent(R.id.baris_kastamer, fill)
                views
            }
            "d" -> {
                // Folder tanggal: tap = buka/tutup. Kunci pakai kastamer
                // induknya (dilacak dari urutan baris), bukan dari tanggal saja.
                val tanggal = row.optString("tanggal", "")
                val kastamer = kastamerDariPosisi(position)
                val kunci = "d:$kastamer|$tanggal"
                val buka = isBuka(kunci)
                val views = RemoteViews(
                    context.packageName, R.layout.po_widget_row_tanggal
                )
                views.setTextViewText(R.id.row_tanggal_teks, tanggal)
                views.setTextViewText(
                    R.id.row_tanggal_total, rupiah(row.optDouble("total", 0.0))
                )
                views.setTextViewText(
                    R.id.row_tanggal_panah, if (buka) "\u25BC" else "\u25B6"
                )
                val fill = Intent().apply {
                    action = PoWidgetProvider.ACTION_TOGGLE_FOLDER
                    putExtra(PoWidgetProvider.EXTRA_FOLDER, kunci)
                }
                views.setOnClickFillInIntent(R.id.baris_tanggal, fill)
                views
            }
            else -> {
                // Daun PO: bisa di-tap, membawa dbId lewat fill-in intent.
                val views = RemoteViews(
                    context.packageName, R.layout.po_widget_row_po
                )
                val nomor = row.optString("nomor", "")
                val jumlahItem = row.optInt("jumlahItem", 0)
                val dicek = row.optBoolean("dicek", false)
                views.setTextViewText(
                    R.id.row_po_nomor,
                    if (nomor.isEmpty()) "(tanpa nomor)" else nomor
                )
                views.setTextViewText(
                    R.id.row_po_sub,
                    "$jumlahItem item \u2022 ${rupiah(row.optDouble("total", 0.0))}"
                )
                // Lingkaran status: ✓ kalau sudah dicek, ○ kalau belum.
                views.setTextViewText(R.id.row_po_status, if (dicek) "\u2713" else "\u25CB")
                val fill = Intent().apply {
                    action = PoWidgetProvider.ACTION_BUKA_PO
                    putExtra(PoWidgetProvider.EXTRA_PO_DBID, row.optInt("dbId", -1))
                }
                views.setOnClickFillInIntent(R.id.bariss_po, fill)
                // 4 tombol aksi, persis seperti baris PO in-app. Masing-masing
                // membawa action + dbId sendiri lewat fill-in intent.
                val dbId = row.optInt("dbId", -1)
                views.setOnClickFillInIntent(
                    R.id.row_po_edit,
                    Intent().apply {
                        action = PoWidgetProvider.ACTION_EDIT_PO
                        putExtra(PoWidgetProvider.EXTRA_PO_DBID, dbId)
                    }
                )
                views.setOnClickFillInIntent(
                    R.id.row_po_preview,
                    Intent().apply {
                        action = PoWidgetProvider.ACTION_PREVIEW_PO
                        putExtra(PoWidgetProvider.EXTRA_PO_DBID, dbId)
                    }
                )
                views.setOnClickFillInIntent(
                    R.id.row_po_pdf,
                    Intent().apply {
                        action = PoWidgetProvider.ACTION_PDF_PO
                        putExtra(PoWidgetProvider.EXTRA_PO_DBID, dbId)
                    }
                )
                views.setOnClickFillInIntent(
                    R.id.row_po_hapus,
                    Intent().apply {
                        action = PoWidgetProvider.ACTION_HAPUS_PO
                        putExtra(PoWidgetProvider.EXTRA_PO_DBID, dbId)
                    }
                )
                views
            }
        }
    }

    override fun getLoadingView(): RemoteViews? = null

    override fun getViewTypeCount(): Int = 3 // kastamer, tanggal, PO

    override fun getItemId(position: Int): Long = position.toLong()

    override fun hasStableIds(): Boolean = true

    // Apakah kunci folder ini sedang terbuka (di 'po_widget_buka')?
    private fun isBuka(kunci: String): Boolean {
        val prefs = context.getSharedPreferences(
            PoWidgetProvider.PREFS_BUKA, Context.MODE_PRIVATE
        )
        return prefs.getStringSet(PoWidgetProvider.KEY_BUKA, emptySet())
            ?.contains(kunci) == true
    }

    // Kastamer induk untuk baris tanggal di posisi ini: cari baris 'k'
    // terdekat di ATAS posisi ini dalam daftar tampil.
    private fun kastamerDariPosisi(posisi: Int): String {
        for (i in posisi downTo 0) {
            val row = tampil.optJSONObject(i) ?: continue
            if (row.optString("t", "") == "k") return row.optString("nama", "")
        }
        return ""
    }

    // Rupiah pakai titik, sama seperti tempat lain di luar layar kalkulator.
    private fun rupiah(v: Double): String {
        val negatif = v < 0
        var s = kotlin.math.abs(v).toLong().toString()
        val buf = StringBuilder()
        while (s.length > 3) {
            buf.insert(0, "." + s.substring(s.length - 3))
            s = s.substring(0, s.length - 3)
        }
        buf.insert(0, s)
        return (if (negatif) "-" else "") + "Rp " + buf.toString()
    }
}
