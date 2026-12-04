import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

// FIX GENERICS: file ini pernah rusak karena editor web memakan semua
// <...> (generics) sampai hilang dari kode.
// File ini ditulis ulang lengkap dengan generics dipulihkan.
// JANGAN edit file ini lewat editor web — pakai Upload files.
class PoHomescreenSync {
  static const _channel = MethodChannel('po_widget');
  static const _keyData = 'po_widget_data';
  static const _keyBuka = 'po_widget_buka_dbid';
  static const _keyAksi = 'po_widget_aksi';

  static Future<void> simpan(
      List<Map<String, dynamic>> poTersimpan) async {
    try {
      final rows = <Map<String, dynamic>>[];
      var totalSemua = 0.0;
      var jumlahPo = 0;

      final daftar = poTersimpan.take(100).toList();
      final perKastamer =
          <String, Map<String, List<Map<String, dynamic>>>>{};

      for (final po in daftar) {
        final kastamer = ('${po['pelanggan'] ?? ''}').trim();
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

        perKastamer.putIfAbsent(
            kunciKastamer, () => <String, List<Map<String, dynamic>>>{});
        perKastamer[kunciKastamer]!.putIfAbsent(
            kunciTanggal, () => <Map<String, dynamic>>[]);
        perKastamer[kunciKastamer]![kunciTanggal]!.add(po);
      }

      for (final entriKastamer in perKastamer.entries) {
        final totalKastamer = entriKastamer.value.values
            .expand((l) => l)
            .fold<double>(
                0, (a, po) => a + ((po['total'] as num?)?.toDouble() ?? 0));

        rows.add({
          't': 'k',
          'nama': entriKastamer.key,
          'total': totalKastamer,
          'jumlahTanggal': entriKastamer.value.length,
        });

        for (final entriTanggal in entriKastamer.value.entries) {
          final totalTanggal = entriTanggal.value.fold<double>(
              0, (a, po) => a + ((po['total'] as num?)?.toDouble() ?? 0));

          rows.add({
            't': 'd',
            'nama': entriKastamer.key,
            'tanggal': entriTanggal.key,
            'total': totalTanggal,
            'jumlahPo': entriTanggal.value.length,
          });

          for (final po in entriTanggal.value) {
            final total = ((po['total'] as num?)?.toDouble() ?? 0);
            totalSemua += total;
            jumlahPo++;

            final rawDicek = po['dicek'];
            final sudahDicek = rawDicek == true ||
                rawDicek == 1 ||
                rawDicek.toString() == '1' ||
                rawDicek.toString().toLowerCase() == 'true';

            rows.add({
              't': 'p',
              'dbId': po['dbId'],
              'tanggal': entriTanggal.key,
              'nomor': '${po['nomor'] ?? ''}',
              'pelanggan': entriKastamer.key,
              'total': total,
              'jumlahItem': (po['items'] as List?)?.length ?? 0,
              'dicek': sudahDicek,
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
        }),
      );

      try {
        await _channel.invokeMethod('update');
      } catch (_) {}
    } catch (_) {}
  }

  static Future<int?> ambilPoDibuka() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final dbId = prefs.getInt(_keyBuka);
    if (dbId != null) {
      await prefs.remove(_keyBuka);
    }
    return dbId;
  }

  static Future<String?> ambilAksiDibuka() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final aksi = prefs.getString(_keyAksi);
    if (aksi != null) {
      await prefs.remove(_keyAksi);
    }
    return aksi;
  }
}
