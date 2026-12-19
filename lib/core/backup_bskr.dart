import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart'; // PlatformException (picker gagal)
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'po_database.dart';

// BACKUP / RESTORE .BSKR (tombol BACKUP ganti AC, tombol RESTORE ganti OFF).
//
// Format file: JSON biasa dengan ekstensi .bskr (bukan terenkripsi),
// supaya bisa dibuka / diperiksa isinya kalau perlu:
//   { "format": "BSKR", "versi": 1, "app": "po_kalkulator_p2p",
//     "dibuat": "2026-12-04T07:56:00.000",
//     "po": [...], "barang": [...], "pelanggan": [...],
//     "alias": {...}, "stepDraf": [...], "poDraf": [...], "logStep": [...] }
//
// Isi tiap tabel diambil persis dari yang dikembalikan PoDatabase
// (muatSemuaPo / muatBarang / dst), jadi restore tinggal memanggil
// method simpan yang sama — tidak ada logika konversi baru.
// Catatan: chain POT / + / - / x ikut tersimpan karena item PO di sini
// membawa kunci 'chain' (butuh PoDatabase v10 ke atas; di DB lama
// chain tidak ada di backup dan restore jalan normal tanpa chain).
class BackupBskr {
  static const format = 'BSKR';
  static const versi = 1;

  // ===== EXPORT =====

  static Future<Map<String, dynamic>> ekspor(PoDatabase db) async {
    final po = await db.muatSemuaPo();
    final barang = await db.muatBarang();
    final pelanggan = await db.muatDataPelanggan();
    final alias = await db.muatAliasCopas();
    final stepDraf = await db.muatStepDraf();
    final poDraf = await db.muatPoDraf();
    final logStep = await db.muatLogStep();
    return {
      'format': format,
      'versi': versi,
      'app': 'po_kalkulator_p2p',
      'dibuat': DateTime.now().toIso8601String(),
      'po': po,
      'barang': barang,
      'pelanggan': pelanggan,
      'alias': alias,
      'stepDraf': stepDraf,
      'poDraf': poDraf,
      'logStep': logStep,
    };
  }

  static String namaFileBackup([DateTime? sekarang]) {
    final t = sekarang ?? DateTime.now();
    String dua(int v) => v.toString().padLeft(2, '0');
    return 'backup_baskoro_wingchun_'
        '${t.year}${dua(t.month)}${dua(t.day)}_'
        '${dua(t.hour)}${dua(t.minute)}${dua(t.second)}.bskr';
  }

  /// Tulis file .bskr lalu buka lembar bagikan (WA / Drive / Files),
  /// supaya pengguna sendiri yang memilih mau disimpan di mana.
  /// Mengembalikan ringkasan isi untuk SnackBar.
  static Future<String> eksporDanBagikan(PoDatabase db) async {
    final data = await ekspor(db);
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/${namaFileBackup()}');
    await file.writeAsString(jsonEncode(data));
    await Share.shareXFiles(
      [XFile(file.path)],
      text: 'Backup Kalkulator PO Baskoro Wingchun (${ringkasan(data)})',
    );
    return ringkasan(data);
  }

  // ===== IMPORT =====

  /// Buka pemilih file, baca 1 file .bskr. Mengembalikan Map data,
  /// atau null kalau pengguna batal. Melempar [FormatException]
  /// kalau file bukan backup .bskr yang valid.
  static Future<Map<String, dynamic>?> pilihFileBskr() async {
    // KENAPA RESTORE GAGAL (cek 1): FileType.custom + ekstensi asing (.bskr)
    // tidak dikenal sistem Android di sebagian HP -> file_picker melempar
    // PlatformException 'Unsupported filter' (lihat screenshot error).
    // FIX: coba filter .bskr dulu; kalau sistem menolak, jatuh ke
    // FileType.any lalu ekstensi .bskr dicek manual di bawah.
    FilePickerResult? hasil;
    try {
      hasil = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['bskr'],
        withData: true,
      );
    } on PlatformException {
      hasil = await FilePicker.platform.pickFiles(
        type: FileType.any,
        withData: true,
      );
    }
    if (hasil == null || hasil.files.isEmpty) return null;
    final picked = hasil.files.single;
    // Cek ekstensi berlaku untuk KEDUA jalur (custom + any).
    if (!picked.name.toLowerCase().endsWith('.bskr')) {
      throw const FormatException(
          'Pilih file backup .bskr (Baskoro Wingchun).');
    }
    final isi = await _bacaIsiFile(picked);
    final dec = jsonDecode(isi);
    if (dec is! Map<String, dynamic> || dec['format'] != format) {
      throw const FormatException(
          'File ini bukan backup .bskr Kalkulator PO.');
    }
    return dec;
  }

  /// Baca isi file hasil picker, 3 jalur berlapis (cek 2):
  ///  1. bytes (withData: true) — tercepat, tanpa urusan path.
  ///  2. picked.xFile — bisa baca content:// dari Files / Drive.
  ///     File(path) GAGAL di path content://, jadi jalur ini wajib ada
  ///     kalau file dipilih dari Drive / aplikasi Files.
  ///  3. File(path) — jalur lama, untuk path file biasa.
  /// Kalau ketiganya gagal, pesan jelas: pilih dari Download / penyimpanan HP.
  static Future<String> _bacaIsiFile(PlatformFile picked) async {
    if (picked.bytes != null) return utf8.decode(picked.bytes!);
    try {
      return await picked.xFile.readAsString();
    } catch (_) {}
    if (picked.path != null) {
      try {
        return await File(picked.path!).readAsString();
      } catch (_) {}
    }
    throw const FormatException(
        'File tidak bisa dibaca. Coba pilih file .bskr dari folder '
        'Download / penyimpanan HP, bukan dari Drive.');
  }

  static String ringkasan(Map<String, dynamic> data) {
    int hitung(Object? v) => v is List ? v.length : 0;
    return '${hitung(data['po'])} PO • '
        '${hitung(data['barang'])} barang • '
        '${hitung(data['pelanggan'])} pelanggan • '
        '${hitung(data['stepDraf'])} step draf';
  }

  // ===== RESTORE =====
  // Restore MENGGANTI semua data: PO lama dihapus lalu ditulis ulang
  // dari backup, barang ditulis ulang (simpanBarang sudah hapus dulu),
  // pelanggan dihapus lalu ditulis ulang, draf + log ditulis ulang.
  // Alias digabung (upsert per kunci) karena tidak ada hapus-per-alias.

  static Future<void> terapkanRestore(
      PoDatabase db, Map<String, dynamic> data) async {
    // 1. Pelanggan: hapus semua, tulis ulang dari backup.
    final pelangganLama = await db.muatDataPelanggan();
    for (final p in pelangganLama) {
      try {
        await db.hapusDataPelanggan(
            id: (p['id'] ?? '').toString(), namaOrang: (p['namaOrang'] ?? '').toString());
      } catch (_) {}
    }
    final pelangganBaru = (data['pelanggan'] as List?) ?? [];
    for (final p in pelangganBaru) {
      if (p is! Map) continue;
      await db.simpanDataPelanggan(
        id: '${p['id'] ?? ''}',
        namaOrang: '${p['namaOrang'] ?? ''}',
        nomorWA: '${p['nomorWA'] ?? ''}',
      );
    }

    // 2. Alias copas: gabung (upsert per kunci).
    final aliasBaru = (data['alias'] as Map?) ?? {};
    for (final entri in aliasBaru.entries) {
      await db.simpanAliasCopas(
        namaCopas: '${entri.key}',
        kodeBarang: '${entri.value}',
      );
    }

    // 3. Barang LS: simpanBarang sudah hapus semua lalu tulis ulang.
    final barangBaru = (data['barang'] as List?) ?? [];
    await db.simpanBarang(
        barangBaru.map((e) => Map<String, dynamic>.from(e as Map)).toList());

    // 4. PO tersimpan: hapus semua, tulis ulang dari backup.
    final poLama = await db.muatSemuaPo();
    for (final p in poLama) {
      final id = (p['id'] as num?)?.toInt();
      if (id != null) await db.hapusPo(id);
    }
    final poBaru = (data['po'] as List?) ?? [];
    for (final p in poBaru) {
      if (p is! Map) continue;
      final items = (p['items'] as List?) ?? [];
      await db.simpanPoBaru(
        nomor: '${p['nomor'] ?? ''}',
        tanggal: '${p['tanggal'] ?? ''}',
        pelanggan: '${p['pelanggan'] ?? ''}',
        total: (p['total'] as num?)?.toDouble() ?? 0,
        items: items.map((e) => Map<String, dynamic>.from(e as Map)).toList(),
        nomorWA: '${p['nomorWA'] ?? ''}',
        dicek: p['dicek'] == 1 || p['dicek'] == true,
        // SEGEL ikut direstore, supaya PO hasil restore tetap terverifikasi
        // (tanpa 2 baris ini, segel hilang -> PO lama dianggap belum bersegel).
        // Butuh po_database v11 (kolom kode_acak & segel).
        kodeAcak: '${p['kodeAcak'] ?? ''}',
        segel: '${p['segel'] ?? ''}',
      );
    }

    // 5. Draf CEK + draf PO aktif: tulis ulang (method simpan sudah hapus dulu).
    final stepBaru = (data['stepDraf'] as List?) ?? [];
    await db.simpanStepDraf(
        stepBaru.map((e) => Map<String, dynamic>.from(e as Map)).toList());
    final poDrafBaru = (data['poDraf'] as List?) ?? [];
    final poDrafList =
        poDrafBaru.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    await db.simpanPoDraf(poDrafList,
        pelanggan: poDrafList.isEmpty
            ? ''
            : '${poDrafList.first['pelanggan'] ?? ''}',
        nomorWA:
            poDrafList.isEmpty ? '' : '${poDrafList.first['nomorWA'] ?? ''}',
        alamat:
            poDrafList.isEmpty ? '' : '${poDrafList.first['alamat'] ?? ''}');

    // 6. Log step (riwayat): hapus semua, tulis ulang dari backup.
    await db.hapusSemuaLogStep();
    final logBaru = (data['logStep'] as List?) ?? [];
    for (final s in logBaru) {
      if (s is! Map) continue;
      await db.tambahLogStep(
        item: '${s['item'] ?? ''}',
        rumus: '${s['rumus'] ?? ''}',
        namaBarang: '${s['namaBarang'] ?? ''}',
        hargaAcuan: (s['hargaAcuan'] as num?)?.toDouble() ?? 0,
        satuanAngka: (s['satuanAngka'] as num?)?.toDouble() ?? 1,
        opSatuan: '${s['opSatuan'] ?? 'x'}',
        harga: (s['harga'] as num?)?.toDouble() ?? 0,
        qty: (s['qty'] as num?)?.toDouble() ?? 0,
        jumlah: (s['jumlah'] as num?)?.toDouble() ?? 0,
        satuan: '${s['satuan'] ?? ''}',
      );
    }
  }
}
