package com.example.kalkulator_po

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
class PoWidgetService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory {
        return PoWidgetFactory(applicationContext)
    }
}

private class PoWidgetFactory(
    private val context: Context
) : RemoteViewsService.RemoteViewsFactory {

    // Satu baris: JSONObject dengan 't' = 'k' (kastamer) / 'd' (tanggal) / 'p' (PO).
    private var rows: JSONArray = JSONArray()

    override fun onCreate() = Unit

    override fun onDataSetChanged() {
        // Dipanggil tiap provider refresh: baca ulang snapshot terbaru.
        val prefs = context.getSharedPreferences(
            "FlutterSharedPreferences", Context.MODE_PRIVATE
        )
        val mentah = prefs.getString("flutter.po_widget_data", null)
        if (mentah.isNullOrEmpty()) {
            rows = JSONArray()
            return
        }
        try {
            val data = JSONObject(mentah)
            rows = data.optJSONArray("rows") ?: JSONArray()
        } catch (_: Exception) {
            rows = JSONArray()
        }
    }

    override fun onDestroy() {
        rows = JSONArray()
    }

    override fun getCount(): Int = rows.length()

    override fun getViewAt(position: Int): RemoteViews {
        val row = rows.optJSONObject(position) ?: JSONObject()
        return when (row.optString("t", "")) {
            "k" -> {
                // Header kastamer.
                val views = RemoteViews(
                    context.packageName, R.layout.po_widget_row_kastamer
                )
                views.setTextViewText(R.id.row_kastamer_nama, row.optString("nama", ""))
                views.setTextViewText(
                    R.id.row_kastamer_total, rupiah(row.optDouble("total", 0.0))
                )
                views
            }
            "d" -> {
                // Subheader tanggal.
                val views = RemoteViews(
                    context.packageName, R.layout.po_widget_row_tanggal
                )
                views.setTextViewText(
                    R.id.row_tanggal_teks, row.optString("tanggal", "")
                )
                views.setTextViewText(
                    R.id.row_tanggal_total, rupiah(row.optDouble("total", 0.0))
                )
                views
            }
            else -> {
                // Daun PO: bisa di-tap, membawa dbId lewat fill-in intent.
                val views = RemoteViews(
                    context.packageName, R.layout.po_widget_row_po
                )
                val nomor = row.optString("nomor", "")
                val pelanggan = row.optString("pelanggan", "")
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
                views.setTextViewText(
                    R.id.row_po_pelanggan,
                    if (pelanggan.isEmpty()) "Tanpa Kastamer" else pelanggan
                )
                // Lingkaran status: ✓ kalau sudah dicek, ○ kalau belum.
                views.setTextViewText(R.id.row_po_status, if (dicek) "\u2713" else "\u25CB")
                val fill = Intent().putExtra("po_dbid", row.optInt("dbId", -1))
                views.setOnClickFillInIntent(R.id.bariss_po, fill)
                views
            }
        }
    }

    override fun getLoadingView(): RemoteViews? = null

    override fun getViewTypeCount(): Int = 3 // kastamer, tanggal, PO

    override fun getItemId(position: Int): Long = position.toLong()

    override fun hasStableIds(): Boolean = true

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
