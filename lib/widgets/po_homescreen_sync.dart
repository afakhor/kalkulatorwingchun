import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Jembatan Flutter -> homescreen widget Android.
///
/// Cara kerja:
/// 1. Flutter merakit snapshot arsip PO jadi JSON (kastamer -> tanggal -> PO,
///    bentuk datar karena RemoteViews tidak bisa expand/collapse).
/// 2. JSON disimpan ke SharedPreferences key 'po_widget_data'.
///    File-nya 'FlutterSharedPreferences', key tersimpan 'flutter.po_widget_data'.
///    Sisi Kotlin membaca file + key yang sama persis.
/// 3. Flutter memanggil MethodChannel 'po_widget' -> 'update' supaya provider
///    langsung refresh, tanpa menunggu updatePeriodMillis 30 menit.
/// 4. Saat PO di-tap di widget, MainActivity menulis dbId PO itu ke key
///    'po_widget_buka_dbid'. [ambilPoDibuka] membacanya sekali lalu menghapus,
///    supaya tidak terbuka berulang-ulang tiap aplikasi dibuka.
class PoHomescreenSync {
  static const _channel = MethodChannel('po_widget');
  static const _keyData = 'po_widget_data';
  static const _keyBuka = 'po_widget_buka_dbid';

  /// Kirim snapshot [_poTersimpan] ke homescreen widget.
  /// Panggil setiap kali arsip berubah: sesudah _muatDariDB, sesudah simpan PO,
  /// sesudah hapus PO.
  static Future<void> simpan(List<Map<String, dynamic>> poTersimpan) async {
    try {
      final rows = <Map<String, dynamic>>[];
      var totalSemua = 0.0;
      var jumlahPo = 0;

      // Urutan dari _poTersimpan dipertahankan (terbaru dulu).
      // Batasi 100 PO terbaru supaya data tidak terlalu besar.
      final daftar = poTersimpan.take(100).toList();

      // Kelompokkan: kastamer -> tanggal (per hari) -> PO.
      final perKastamer = <String, Map<String, List<Map<String, dynamic>>>>{};
      for (final po in daftar) {
        final kastamer = ('${po['pelanggan'] ?? ''}').trim();
        // Arsip widget: tanpa nama -> grup 'kastamer'. Data PO-nya tetap
        // 'Tanpa Nama', jadi form PO / nota / PDF tidak berubah.
        final kunciKastamer = kastamer.isEmpty || kastamer == 'Tanpa Nama'
            ? 'kastamer'
            : kastamer;
        final tanggalMentah = ('${po['tanggal'] ?? ''}').trim();
        final parsed = DateTime.tryParse(tanggalMentah);
        final kunciTanggal = tanggalMentah.isEmpty
            ? 'Tanpa Tanggal'
            : (parsed != null
                ? '${parsed.day.toString().padLeft(2, '0')}/${parsed.month.toString().padLeft(2, '0')}/${parsed.year}'
                : tanggalMentah);
        perKastamer.putIfAbsent(kunciKastamer, () => {});
        perKastamer[kunciKastamer]!.putIfAbsent(kunciTanggal, () => []);
        perKastamer[kunciKastamer]![kunciTanggal]!.add(po);
      }

      for (final entriKastamer in perKastamer.entries) {
        final totalKastamer = entriKastamer.value.values
            .expand((l) => l)
            .fold<double>(
                0, (a, po) => a + ((po['total'] as num?)?.toDouble() ?? 0));
        rows.add({
          't': 'k', // header kastamer
          'nama': entriKastamer.key,
          'total': totalKastamer,
        });
        for (final entriTanggal in entriKastamer.value.entries) {
          final totalTanggal = entriTanggal.value.fold<double>(0,
              (a, po) => a + ((po['total'] as num?)?.toDouble() ?? 0));
          rows.add({
            't': 'd', // subheader tanggal
            // V2 (FIX FOLDER HILANG): baris tanggal WAJIB bawa 'nama'
            // (kunci kastamer). Sebelumnya tidak ada -> Provider
            // mengecek buka.contains("k:<nama>") dengan nama "" ->
            // tidak pernah cocok -> folder tanggal TIDAK PERNAH tampil.
            'nama': entriKastamer.key,
            'tanggal': entriTanggal.key,
            'total': totalTanggal,
          });
          for (final po in entriTanggal.value) {
            final total = ((po['total'] as num?)?.toDouble() ?? 0);
            totalSemua += total;
            jumlahPo++;
            rows.add({
              't': 'p', // daun PO, bisa di-tap
              'dbId': po['dbId'],
              // V2 (FIX FOLDER HILANG): baris PO WAJIB bawa 'tanggal'.
              // Sebelumnya tidak ada -> Provider mengecek
              // buka.contains("d:<pelanggan>|<tanggal>") dengan tanggal ""
              // -> tidak pernah cocok -> daun PO TIDAK PERNAH tampil.
              'tanggal': entriTanggal.key,
              'nomor': '${po['nomor'] ?? ''}',
              // Daun PO tampilkan label grupnya, jadi PO tanpa nama di widget
              // tampil 'kastamer', bukan 'Tanpa Nama'.
              'pelanggan': entriKastamer.key,
              'total': total,
              'jumlahItem': (po['items'] as List?)?.length ?? 0,
              'dicek': po['dicek'] == true,
            });
          }
        }
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          _keyData,
          jsonEncode({
            'jumlahPo': jumlahPo,
            'totalSemua': totalSemua,
            'rows': rows,
          }));
      // Picu provider Kotlin untuk refresh sekarang juga.
      try {
        await _channel.invokeMethod('update');
      } catch (_) {
        // MethodChannel belum siap (misal di test) -> widget tetap ke-update
        // lewat updatePeriodMillis 30 menit.
      }
    } catch (_) {
      // Sync widget tidak boleh menggagalkan simpan PO.
    }
  }

  /// Baca dbId PO yang di-tap di homescreen widget, sekali saja.
  /// Dipanggil sekali sesudah _muatDariDB di initState.
  /// Kembalikan null kalau tidak ada tap dari widget.
  static Future<int?> ambilPoDibuka() async {
    final prefs = await SharedPreferences.getInstance();
    final dbId = prefs.getInt(_keyBuka);
    if (dbId != null) {
      await prefs.remove(_keyBuka);
    }
    return dbId;
  }
}
