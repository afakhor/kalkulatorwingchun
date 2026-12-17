package com.example.kalkulator_po

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar

/// FILTER WIDGET ARSIP PO — tanggal + folder customer + omset.
///
/// Keadaan filter disimpan di SharedPreferences khusus widget:
/// - mode tanggal: "today" (default), "single", "range", atau "all".
/// - customer: nama folder customer; kosong/absen berarti null
///   (semua customer).
///
/// Mode "today" sengaja tidak disimpan sebagai tanggal tetap. Besok
/// widget otomatis menampilkan total hari yang baru, sesuai default
/// "total hari ini". Tanggal tertentu/range baru disimpan sebagai
/// tanggal ISO (yyyy-MM-dd) supaya urutan teksnya sama dengan urutan
/// tanggalnya.
object PoWidgetFilter {
    const val PREFS = "po_widget_filter"

    private const val KEY_MODE = "mode_tanggal"
    private const val KEY_START = "tanggal_mulai"
    private const val KEY_END = "tanggal_selesai"
    private const val KEY_CUSTOMER = "customer"
    private const val KEY_HARI = "hari_terakhir"

    const val MODE_TODAY = "today"
    const val MODE_SINGLE = "single"
    const val MODE_RANGE = "range"
    const val MODE_ALL = "all"

    data class State(
        val mode: String = MODE_TODAY,
        val start: String? = null,
        val end: String? = null,
        val customer: String? = null
    ) {
        /// Rentang efektif hari ini. null..null berarti semua tanggal.
        fun range(today: String = todayIso()): Pair<String?, String?> =
            when (mode) {
                MODE_TODAY -> today to today
                MODE_SINGLE, MODE_RANGE -> start to (end ?: start)
                else -> null to null
            }
    }

    fun read(context: Context): State {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val mode = prefs.getString(KEY_MODE, MODE_TODAY) ?: MODE_TODAY
        val customer = prefs.getString(KEY_CUSTOMER, null)
            ?.trim()
            ?.takeIf { it.isNotEmpty() }
        return State(
            mode = mode,
            start = prefs.getString(KEY_START, null),
            end = prefs.getString(KEY_END, null),
            customer = customer
        )
    }

    /// V20: kembali ke default (Hari ini + semua customer).
    /// Dipanggil saat hari berganti dan saat tombol OFF ditekan.
    fun resetDefault(context: Context) {
        write(context, State())
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_HARI, todayIso())
            .apply()
    }

    /// V20: true bila hari sudah berganti sejak filter terakhir dipakai.
    /// Sekalian mencatat hari ini supaya cek berikutnya tidak mengulang.
    fun hariBerganti(context: Context): Boolean {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val terakhir = prefs.getString(KEY_HARI, null)
        val hariIni = todayIso()
        if (terakhir == hariIni) return false
        prefs.edit().putString(KEY_HARI, hariIni).apply()
        // Pertama kali sesudah update (belum ada penanda): jangan reset,
        // hormati filter yang sedang dipakai user.
        return terakhir != null
    }

    fun write(context: Context, state: State) {
        val editor = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
        editor.putString(KEY_MODE, state.mode)
        if (state.start == null) editor.remove(KEY_START)
        else editor.putString(KEY_START, state.start)
        if (state.end == null) editor.remove(KEY_END)
        else editor.putString(KEY_END, state.end)
        if (state.customer.isNullOrBlank()) editor.remove(KEY_CUSTOMER)
        else editor.putString(KEY_CUSTOMER, state.customer)
        editor.apply()
    }

    /// Baca snapshot yang ditulis Dart ke FlutterSharedPreferences.
    fun readRows(context: Context): List<JSONObject> {
        return try {
            val prefs = context.getSharedPreferences(
                "FlutterSharedPreferences",
                Context.MODE_PRIVATE
            )
            val json = prefs.getString("flutter.po_widget_data", null)
                ?: return emptyList()
            val arr = JSONObject(json).optJSONArray("rows") ?: JSONArray()
            List(arr.length()) { i -> arr.getJSONObject(i) }
        } catch (_: Exception) {
            emptyList()
        }
    }

    fun todayIso(): String {
        val c = Calendar.getInstance()
        return iso(
            c.get(Calendar.YEAR),
            c.get(Calendar.MONTH) + 1,
            c.get(Calendar.DAY_OF_MONTH)
        )
    }

    fun iso(year: Int, month: Int, day: Int): String =
        "%04d-%02d-%02d".format(year, month, day)

    /// Snapshot lama menulis tanggal folder sebagai dd/MM/yyyy.
    /// Ubah ke ISO supaya bisa dibandingkan dengan rentang filter.
    /// "Tanpa Tanggal" / format rusak -> null (hanya tampil saat
    /// filter tanggalnya Semua tanggal).
    fun rowDateIso(row: JSONObject): String? {
        val raw = row.optString("tanggal").trim()
        val parts = raw.split("/")
        if (parts.size != 3) return null
        val day = parts[0].toIntOrNull() ?: return null
        val month = parts[1].toIntOrNull() ?: return null
        val year = parts[2].toIntOrNull() ?: return null
        if (month !in 1..12 || day !in 1..31 || year < 1) return null
        return iso(year, month, day)
    }

    fun dateMatches(dateIso: String?, state: State): Boolean {
        val (start, end) = state.range()
        if (start == null || end == null) return true
        if (dateIso == null) return false
        return dateIso >= start && dateIso <= end
    }

    fun poMatches(row: JSONObject, state: State): Boolean {
        if (row.optString("t") != "p") return false
        val customerOk = state.customer == null ||
            row.optString("pelanggan") == state.customer
        return customerOk && dateMatches(rowDateIso(row), state)
    }

    fun filteredPo(rows: List<JSONObject>, state: State): List<JSONObject> =
        rows.filter { poMatches(it, state) }

    fun omset(rows: List<JSONObject>, state: State): Double =
        filteredPo(rows, state).sumOf { it.optDouble("total", 0.0) }

    /// V19: tidak ada folder yang dibuka otomatis sesudah filter.
    /// Widget mulai dari folder customer biru saja; detail dibuka
    /// manual satu per satu (accordion di PoWidgetProvider).

    fun customerNames(rows: List<JSONObject>): List<String> =
        rows.asSequence()
            .filter { it.optString("t") == "p" }
            .map { it.optString("pelanggan") }
            .filter { it.isNotBlank() }
            .distinct()
            .sortedWith(String.CASE_INSENSITIVE_ORDER)
            .toList()

    /// Total tiap customer pada filter tanggal yang sedang aktif.
    /// Dipakai daftar suggestion supaya angka di samping nama selalu
    /// mengikuti tanggal/range terpilih.
    fun customerOmset(
        rows: List<JSONObject>,
        state: State,
        customer: String?
    ): Double = omset(rows, state.copy(customer = customer))

    fun datesWithPo(rows: List<JSONObject>, customer: String?): Set<String> =
        rows.asSequence()
            .filter { it.optString("t") == "p" }
            .filter { customer == null || it.optString("pelanggan") == customer }
            .mapNotNull { rowDateIso(it) }
            .toSet()

    fun dateLabel(state: State): String {
        val (start, end) = state.range()
        if (start == null || end == null) return "Semua"
        if (state.mode == MODE_TODAY) return "Hari ini"
        if (start == end) return formatDate(start)
        return formatRange(start, end)
    }

    private val monthShort = listOf(
        "Jan", "Feb", "Mar", "Apr", "Mei", "Jun",
        "Jul", "Agu", "Sep", "Okt", "Nov", "Des"
    )

    fun formatDate(isoDate: String): String {
        val p = isoDate.split("-")
        if (p.size != 3) return isoDate
        val month = p[1].toIntOrNull() ?: return isoDate
        return "${p[2].toIntOrNull() ?: p[2]} ${monthShort.getOrElse(month - 1) { "" }} ${p[0]}"
    }

    private fun formatRange(start: String, end: String): String {
        val a = start.split("-")
        val b = end.split("-")
        if (a.size != 3 || b.size != 3) return "${formatDate(start)} – ${formatDate(end)}"
        return if (a[0] == b[0] && a[1] == b[1]) {
            "${a[2].toIntOrNull() ?: a[2]}–${formatDate(end)}"
        } else if (a[0] == b[0]) {
            val month = a[1].toIntOrNull() ?: 1
            "${a[2].toIntOrNull() ?: a[2]} ${monthShort.getOrElse(month - 1) { "" }} – ${formatDate(end)}"
        } else {
            "${formatDate(start)} – ${formatDate(end)}"
        }
    }

    fun formatRibuan(nilai: Double): String {
        val bulat = nilai.toLong()
        val negatif = bulat < 0
        val teks = kotlin.math.abs(bulat).toString()
        val hasil = StringBuilder()
        var hitung = 0
        for (i in teks.length - 1 downTo 0) {
            hasil.insert(0, teks[i])
            hitung++
            if (hitung % 3 == 0 && i > 0) hasil.insert(0, '.')
        }
        return if (negatif) "-$hasil" else hasil.toString()
    }
}
