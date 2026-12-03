package com.example.kalkulator_po

import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import org.json.JSONArray
import org.json.JSONObject

class PoWidgetService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory =
        PoWidgetFactory(applicationContext)
}

private class PoWidgetFactory(private val ctx: Context) : RemoteViewsService.RemoteViewsFactory {

    private var rows: JSONArray = JSONArray()

    override fun onCreate() {}

    override fun onDataSetChanged() {
        rows = JSONArray()
        try {
            val prefs = ctx.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val raw = prefs.getString("flutter.po_widget_data", null) ?: return
            val obj = JSONObject(raw)
            rows = obj.optJSONArray("rows") ?: JSONArray()
        } catch (_: Exception) {
            rows = JSONArray()
        }
    }

    override fun onDestroy() {
        rows = JSONArray()
    }

    override fun getCount(): Int = rows.length()
    override fun getViewTypeCount(): Int = 3
    override fun getItemId(position: Int): Long = position.toLong()
    override fun hasStableIds(): Boolean = true
    override fun getLoadingView(): RemoteViews? = null

    override fun getViewAt(position: Int): RemoteViews {
        val row = try {
            rows.getJSONObject(position)
        } catch (_: Exception) {
            JSONObject()
        }
        return when (row.optString("t", "")) {
            "k" -> RemoteViews(ctx.packageName, R.layout.po_widget_row_kastamer).apply {
                val nama = row.optString("nama", "kastamer")
                val jumlahTanggal = row.optInt("jumlahTanggal", 0)
                setTextViewText(R.id.row_kastamer_nama, "$nama • $jumlahTanggal tanggal")
                setTextViewText(R.id.row_kastamer_total, formatRp(row.optDouble("total", 0.0)))
            }
            "d" -> RemoteViews(ctx.packageName, R.layout.po_widget_row_tanggal).apply {
                val tanggal = row.optString("tanggal", "")
                val jumlahPo = row.optInt("jumlahPo", 0)
                setTextViewText(R.id.row_tanggal_teks, "$tanggal • $jumlahPo PO")
                setTextViewText(R.id.row_tanggal_total, formatRp(row.optDouble("total", 0.0)))
            }
            else -> barisPo(row)
        }
    }

    private fun barisPo(row: JSONObject): RemoteViews {
        var dbId = row.optInt("dbId", -1)
        if (dbId < 0) dbId = row.optInt("id", -1)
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

        return RemoteViews(ctx.packageName, R.layout.po_widget_row_po).apply {
            setTextViewText(R.id.row_po_nomor, if (nomor.isEmpty()) "(tanpa nomor)" else nomor)
            setTextViewText(R.id.row_po_pelanggan, pelanggan)
            setTextViewText(R.id.row_po_sub, "$jumlahItem item • ${formatRp(total)}")
            setImageViewResource(
                R.id.btn_po_cek,
                if (dicek) R.drawable.ic_po_cek_on else R.drawable.ic_po_cek_off
            )

            // Hanya ikon yang diberi fill-in intent; root baris tidak dipasang aksi.
            setOnClickFillInIntent(R.id.btn_po_cek, fillIn("cek", dbId))
            setOnClickFillInIntent(R.id.btn_po_edit, fillIn("edit", dbId))
            setOnClickFillInIntent(R.id.btn_po_preview, fillIn("preview", dbId))
            setOnClickFillInIntent(R.id.btn_po_pdf, fillIn("pdf", dbId))
            setOnClickFillInIntent(R.id.btn_po_hapus, fillIn("hapus", dbId))
        }
    }

    private fun fillIn(aksi: String, dbId: Int): Intent =
        Intent().putExtra("aksi", aksi).putExtra("dbId", dbId)

    private fun formatRp(v: Double): String {
        val s = v.toLong().toString()
        val buf = StringBuilder()
        var sisa = s
        while (sisa.length > 3) {
            buf.insert(0, ".${sisa.substring(sisa.length - 3)}")
            sisa = sisa.substring(0, sisa.length - 3)
        }
        buf.insert(0, sisa)
        return "Rp $buf"
    }
}
