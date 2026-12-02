// =====================================================================
// PATCH MainActivity.kt V2 — terima aksi per ikon dari homescreen widget.
//
// V2 ini MENGGANTIKAN patch V1. Alasannya: home_daftar_po.dart (V14)
// sudah punya jalur dispatch sendiri — _cekPoDariWidget() membaca DUA
// key: ambilPoDibuka() untuk dbId, lalu ambilAksiDibuka() untuk aksinya.
// Jadi MainActivity harus menulis KEDUA key itu, bukan 5 key per aksi.
// JANGAN tambah fungsi _tanganiAksiWidget di home — jalur itu sudah ada.
// =====================================================================

// ---- POTONGAN 1: panggil di onCreate, sesudah super.onCreate(...) ----
//   tanganiIntentWidget(intent)
//
// ---- POTONGAN 2: tambah override ini di dalam class MainActivity ----
//   override fun onNewIntent(intent: Intent) {
//       super.onNewIntent(intent)
//       setIntent(intent)
//       tanganiIntentWidget(intent)
//   }
//
// ---- POTONGAN 3: fungsi ini (tempel di dalam class MainActivity) ----

    /// Terima tap ikon per baris dari homescreen widget.
    /// Provider mengirim action "PO_WIDGET_AKSI" + fill-in intent
    /// (aksi + dbId) dari ikon yang di-tap di PoWidgetService.
    /// Ditulis 2 key yang dibaca Flutter:
    ///   flutter.po_widget_buka_dbid     -> dbId PO (dibaca ambilPoDibuka)
    ///   flutter.po_widget_aksi_dibuka   -> "edit"/"preview"/"pdf"/"hapus"/"cek"
    ///                                      (dibaca ambilAksiDibuka)
    /// Keduanya dihapus Flutter sesudah dibaca sekali, jadi tidak keulang.
    private fun tanganiIntentWidget(intent: Intent?) {
        if (intent?.action != "PO_WIDGET_AKSI") return
        val aksi = intent.getStringExtra("aksi") ?: return
        val dbId = intent.getIntExtra("dbId", -1)
        if (dbId < 0) return
        getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
            .edit()
            .putInt("flutter.po_widget_buka_dbid", dbId)
            .putString("flutter.po_widget_aksi_dibuka", aksi)
            .apply()
    }
