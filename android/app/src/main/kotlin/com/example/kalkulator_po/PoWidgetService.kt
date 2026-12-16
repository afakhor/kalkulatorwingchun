package com.example.kalkulator_po

import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import org.json.JSONObject

/// V17 SCROLL: pengisi baris ListView widget Arsip PO.
///
/// Cara kerja (mirip ListView.builder di Flutter):
///  - onDataSetChanged() = baca data + pilih baris yang tampil
///    (folder kastamer selalu; tanggal kalau kastamer-nya dibuka;
///    PO kalau kastamer DAN tanggal-nya dibuka).
///  - getCount() = berapa baris.
///  - getViewAt(i) = gambar baris ke-i.
/// Klik tiap baris/ikon diisi pakai setOnClickFillInIntent, lalu
/// ditempel Android ke "amplop" setPendingIntentTemplate di provider.
///
/// V18 FILTER: baris disaring dulu oleh PoWidgetFilter (tanggal +
/// customer). Folder customer/tanggal hanya tampil kalau masih punya
/// PO hasil filter, dan total di folder adalah total hasil filter,
/// bukan total sepanjang masa.
class PoWidgetService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory =
        PoWidgetFactory(applicationContext)
}

private class PoWidgetFactory(private val ctx: Context) : RemoteViewsService.RemoteViewsFactory {

    private var rows: List<JSONObject> = emptyList()
    private var buka: Set<String> = emptySet()
    private var totalCustomer: Map<String, Double> = emptyMap()
    private var totalCustomerTanggal: Map<String, Double> = emptyMap()

    override fun onCreate() {}

    override fun onDataSetChanged() {
        buka = ctx.getSharedPreferences(PoWidgetProvider.PREFS_BUKA, Context.MODE_PRIVATE)
            .getStringSet(PoWidgetProvider.PREFS_BUKA, emptySet())?.toSet() ?: emptySet()
        val semua = PoWidgetFilter.readRows(ctx)
        val filter = PoWidgetFilter.read(ctx)
        val hasil = PoWidgetFilter.filteredPo(semua, filter)

        // Total folder mengikuti hasil filter tanggal/customer.
        totalCustomer = hasil.groupBy { it.optString("pelanggan") }
            .mapValues { (_, daftar) -> daftar.sumOf { it.optDouble("total", 0.0) } }
        totalCustomerTanggal = hasil.groupBy {
            "${it.optString("pelanggan")}|${it.optString("tanggal")}"
        }.mapValues { (_, daftar) -> daftar.sumOf { it.optDouble("total", 0.0) } }

        // Folder yang masih punya PO hasil filter.
        val customerHasil = hasil.map { it.optString("pelanggan") }.toSet()
        val customerTanggalHasil = hasil.map {
            "${it.optString("pelanggan")}|${it.optString("tanggal")}"
        }.toSet()

        // Saring filter dulu, lalu sama seperti V10: tanggal hanya
        // tampil kalau folder customer dibuka, PO hanya tampil kalau
        // folder customer DAN tanggal dibuka.
        rows = semua.filter { row ->
            when (row.optString("t")) {
                "k" -> customerHasil.contains(row.optString("nama"))
                "d" -> customerTanggalHasil.contains(
                    "${row.optString("nama")}|${row.optString("tanggal")}"
                ) && buka.contains("k:${row.optString("nama")}")
                "p" -> PoWidgetFilter.poMatches(row, filter) &&
                    buka.contains("k:${row.optString("pelanggan")}") &&
                    buka.contains("d:${row.optString("pelanggan")}|${row.optString("tanggal")}")
                else -> false
            }
        }
    }

    override fun onDestroy() {
        rows = emptyList()
    }

    override fun getCount(): Int = rows.size
    override fun getViewTypeCount(): Int = 3
    override fun getItemId(position: Int): Long = position.toLong()
    override fun hasStableIds(): Boolean = false
    override fun getLoadingView(): RemoteViews? = null

    override fun getViewAt(position: Int): RemoteViews {
        val row = rows.getOrNull(position) ?: JSONObject()
        return when (row.optString("t")) {
            "k" -> barisKastamer(row)
            "d" -> barisTanggal(row)
            else -> barisPo(row)
        }
    }

    // ===== Baris folder kastamer (biru) =====
    private fun barisKastamer(row: JSONObject): RemoteViews {
        val nama = row.optString("nama")
        val kunci = "k:$nama"
        return RemoteViews(ctx.packageName, R.layout.po_widget_row_kastamer).apply {
            setTextViewText(R.id.row_kastamer_nama, nama)
            setTextViewText(R.id.row_kastamer_total, "Rp ${formatRibuan(totalCustomer[nama] ?: 0.0)}")
            setTextViewText(R.id.row_kastamer_panah, if (buka.contains(kunci)) "▼" else "▶")
            setOnClickFillInIntent(R.id.baris_kastamer, isiFolder(kunci))
        }
    }

    // ===== Baris folder tanggal (kuning) =====
    private fun barisTanggal(row: JSONObject): RemoteViews {
        val tanggal = row.optString("tanggal")
        val kunci = "d:${row.optString("nama")}|$tanggal"
        return RemoteViews(ctx.packageName, R.layout.po_widget_row_tanggal).apply {
            setTextViewText(R.id.row_tanggal_teks, tanggal)
            setTextViewText(R.id.row_tanggal_total, "Rp ${formatRibuan(totalCustomerTanggal["${row.optString("nama")}|$tanggal"] ?: 0.0)}")
            setTextViewText(R.id.row_tanggal_panah, if (buka.contains(kunci)) "▼" else "▶")
            setOnClickFillInIntent(R.id.baris_tanggal, isiFolder(kunci))
        }
    }

    // ===== Baris PO: tap teks = buka, + 5 ikon aksi =====
    private fun barisPo(row: JSONObject): RemoteViews {
        var dbId = row.optInt("dbId", -1)
        if (dbId < 0) dbId = row.optInt("id", -1)
        val dicek = when (val v = row.opt("dicek")) {
            is Boolean -> v
            is Number -> v.toInt() != 0
            is String -> v == "1" || v.equals("true", ignoreCase = true)
            else -> false
        }
        return RemoteViews(ctx.packageName, R.layout.po_widget_row_po).apply {
            setTextViewText(R.id.row_po_nomor, row.optString("nomor"))
            setTextViewText(R.id.row_po_pelanggan, row.optString("pelanggan"))
            setTextViewText(
                R.id.row_po_sub,
                "${row.optInt("jumlahItem", 0)} item • Rp ${formatRibuan(row.optDouble("total", 0.0))}"
            )
            setImageViewResource(
                R.id.btn_po_cek,
                if (dicek) R.drawable.ic_po_cek_on else R.drawable.ic_po_cek_off
            )
            setOnClickFillInIntent(R.id.baris_po, isiPo(PoWidgetProvider.ACTION_BUKA_PO, dbId))
            setOnClickFillInIntent(R.id.btn_po_cek, isiPo(PoWidgetProvider.ACTION_CEK_PO, dbId))
            setOnClickFillInIntent(R.id.btn_po_edit, isiPo(PoWidgetProvider.ACTION_EDIT_PO, dbId))
            setOnClickFillInIntent(R.id.btn_po_preview, isiPo(PoWidgetProvider.ACTION_PREVIEW_PO, dbId))
            setOnClickFillInIntent(R.id.btn_po_pdf, isiPo(PoWidgetProvider.ACTION_PDF_PO, dbId))
            setOnClickFillInIntent(R.id.btn_po_hapus, isiPo(PoWidgetProvider.ACTION_HAPUS_PO, dbId))
        }
    }

    // Isi amplop klik folder: aksi apa saja + kunci folder.
    private fun isiFolder(kunci: String): Intent = Intent()
        .putExtra(PoWidgetProvider.KEY_AKSI, PoWidgetProvider.ACTION_KLIK_BARIS)
        .putExtra(PoWidgetProvider.KEY_KUNCI, kunci)
        .putExtra(PoWidgetProvider.KEY_DBID, -1)

    // Isi amplop klik PO: aksi + dbId, tanpa kunci folder.
    private fun isiPo(aksi: String, dbId: Int): Intent = Intent()
        .putExtra(PoWidgetProvider.KEY_AKSI, aksi)
        .putExtra(PoWidgetProvider.KEY_DBID, dbId)

    private fun formatRibuan(nilai: Double): String {
        val teks = nilai.toLong().toString()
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
