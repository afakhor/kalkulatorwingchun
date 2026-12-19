import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

// PO + Log Step + Cache Pelanggan + Alias Copas, tersimpan di SQLite (sqflite, tanpa codegen).
//
// Modelnya:
//   - Log step (riwayat) = 1 step = 1 subtotal. Tiap step baru langsung tercatat.
//     Riwayat TIDAK nunggu PO.
//   - PO = kumpulan step (1 paragraf). Disimpan lewat tombol "Simpan PO".
//   - Pelanggan = nama yang pernah diinput sekali -> dipakai lagi untuk saran otomatis.
//   - Alias copas = pasangan nama copasan -> kode barang LS, dipelajari dari pilih
//     manual di CPS. Lain kali nama copasan yang sama langsung cocok otomatis.
//
// Tabel:
//   po_tersimpan      -> 1 baris = 1 PO (nomor, tanggal, pelanggan, total)
//   po_item_tersimpan -> step / item di dalam 1 PO
//   log_step          -> log tiap step (riwayat)
//   pelanggan         -> cache nama pelanggan
//   alias_copas       -> nama copasan -> kode barang LS
//   barang            -> daftar barang LS (kode, nama, kategori, harga1, satuan, varian, satuanList)
//   step_draf         -> step CEK yang sedang dikerjakan (draf). Disimpan tiap step berubah,
//                        dimuat lagi saat buka aplikasi — jadi tutup aplikasi tidak hilang.
//
// TAMBAHAN FIX (tanpa mengubah fungsi lain):
//   - hapusPoDraf()      -> bersihkan draf PO aktif setelah PO tersimpan.
//                           Tanpa ini PO berikutnya mulai dari sisa PO lama -> merge / timpa.
//   - sudahAdaNomorPo()  -> cek nomor PO sudah dipakai atau belum, dipakai pemanggil
//                           untuk memutuskan insert vs update dari nomor, bukan dari
//                           ingatan variabel yang bisa basi.
class PoDatabase {
  static const _namaFile = 'po_kalkulator.sqlite';
  static const _versi = 12; // v12: + pelanggan/nomor_wa/alamat di po_draf (nama customer draf tidak hilang) | v11: + kode_acak & segel di po_tersimpan (FIX: segel faktur tersimpan di DB, tidak hilang setelah restart) | v10: + nama_barang | v5: + harga_acuan/satuan_angka/op_satuan | v6: + tabel barang & step_draf (draf CEK anti-hilang) | v7: + nomor_wa/dicek di po_tersim | v8: + kolom namaOrang/nomorWA di tabel pelanggan (untuk CustomerNotifier), + satuan di item/log/step_draf, + tabel po_draf (PO aktif anti-hilang) | v9: + harga_list & satuan_per_varian di tabel barang (FIX: Harga Varian 2+ tidak jadi 0 setelah restart) | v10: + chain (JSON TEXT) di po_item_tersimpan, step_draf & po_draf + db_id_revisi di po_draf (FIX: chain POT / + / - / x tidak hilang setelah restart)

  Future<Database>? _dbFuture;

  Future<Database> get _database {
    _dbFuture ??= _buka();
    return _dbFuture!;
  }

  Future<Database> _buka() async {
    final dir = await getDatabasesPath();
    final path = p.join(dir, _namaFile);
    return openDatabase(path, version: _versi,
        onCreate: (db, version) async {
          await db.execute(
            'CREATE TABLE po_tersimpan('
            'id INTEGER PRIMARY KEY AUTOINCREMENT, '
            'nomor TEXT NOT NULL, '
            'tanggal TEXT NOT NULL, '
            'pelanggan TEXT NOT NULL DEFAULT \'\', '
            'total REAL NOT NULL, '
            'nomor_wa TEXT NOT NULL DEFAULT \'\', '
            'dicek INTEGER NOT NULL DEFAULT 0, '
            // v11: garam + segel faktur. Tanpa 2 kolom ini, segel hanya
            // hidup di memori -> hilang setelah restart aplikasi.
            'kode_acak TEXT NOT NULL DEFAULT \'\', '
            'segel TEXT NOT NULL DEFAULT \'\', '
            'dibuat_pada INTEGER NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE po_item_tersimpan('
            'id INTEGER PRIMARY KEY AUTOINCREMENT, '
            'po_id INTEGER NOT NULL, '
            'item TEXT NOT NULL, '
            'rumus TEXT NOT NULL, '
            'nama_barang TEXT NOT NULL DEFAULT \'\', '
            'harga_acuan REAL NOT NULL DEFAULT 0, '
            'satuan_angka REAL NOT NULL DEFAULT 1, '
            'op_satuan TEXT NOT NULL DEFAULT \'x\', '
            'harga REAL NOT NULL, '
            'qty REAL NOT NULL, '
            'jumlah REAL NOT NULL, '
            'satuan TEXT NOT NULL DEFAULT \'\', '
            // FIX CHAIN V10: chain per baris PO disimpan sebagai JSON
            // TEXT, misal [{"ops":"POT","angka":10,"user":true,"source":""}].
            // Tanpa kolom ini, _tulisItems membuang chain -> sesudah
            // restart total PO hitung ulang tanpa POT / chain lain.
            'chain TEXT NOT NULL DEFAULT \'[]\', '
            'urutan INTEGER NOT NULL, '
            'FOREIGN KEY (po_id) REFERENCES po_tersimpan (id))',
          );
          await db.execute(
            'CREATE TABLE log_step('
            'id INTEGER PRIMARY KEY AUTOINCREMENT, '
            'item TEXT NOT NULL, '
            'rumus TEXT NOT NULL, '
            'nama_barang TEXT NOT NULL DEFAULT \'\', '
            'harga_acuan REAL NOT NULL DEFAULT 0, '
            'satuan_angka REAL NOT NULL DEFAULT 1, '
            'op_satuan TEXT NOT NULL DEFAULT \'x\', '
            'harga REAL NOT NULL, '
            'qty REAL NOT NULL, '
            'jumlah REAL NOT NULL, '
            'satuan TEXT NOT NULL DEFAULT \'\', '
            'dibuat_pada INTEGER NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE pelanggan('
            'id INTEGER PRIMARY KEY AUTOINCREMENT, '
            'nama TEXT NOT NULL, '
            'namaOrang TEXT NOT NULL DEFAULT \'\', '
            'nomorWA TEXT NOT NULL DEFAULT \'\', '
            'terakhir_dipakai INTEGER NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE alias_copas('
            'id INTEGER PRIMARY KEY AUTOINCREMENT, '
            'nama_copas TEXT NOT NULL, '
            'kode_barang TEXT NOT NULL, '
            'terakhir_dipakai INTEGER NOT NULL)',
          );
          // v6: barang LS + draf step CEK (biar tutup aplikasi tidak hilang).
          await db.execute(
            'CREATE TABLE barang('
            'id INTEGER PRIMARY KEY AUTOINCREMENT, '
            'kode TEXT NOT NULL, '
            'nama TEXT NOT NULL, '
            'kategori TEXT NOT NULL DEFAULT \'\', '
            'harga1 TEXT NOT NULL DEFAULT \'\', '
            'satuan TEXT NOT NULL DEFAULT \'sak\', '
            'varian TEXT NOT NULL DEFAULT \'\', '
            'satuan_list TEXT NOT NULL DEFAULT \'[]\', '
            'harga_list TEXT NOT NULL DEFAULT \'[]\', '
            'satuan_per_varian TEXT NOT NULL DEFAULT \'[]\')',
          );
          await db.execute(
            'CREATE TABLE step_draf('
            'id INTEGER PRIMARY KEY AUTOINCREMENT, '
            'item TEXT NOT NULL, '
            'rumus TEXT NOT NULL, '
            'nama_barang TEXT NOT NULL DEFAULT \'\', '
            'harga_acuan REAL NOT NULL DEFAULT 0, '
            'satuan_angka REAL NOT NULL DEFAULT 1, '
            'op_satuan TEXT NOT NULL DEFAULT \'x\', '
            'harga REAL NOT NULL, '
            'qty REAL NOT NULL, '
            'jumlah REAL NOT NULL, '
            'satuan TEXT NOT NULL DEFAULT \'\', '
            // FIX CHAIN V10: chain per step CEK (sama seperti PO).
            'chain TEXT NOT NULL DEFAULT \'[]\', '
            'urutan INTEGER NOT NULL)',
          );
          // v7: draf PO aktif (PO Recent) — biar tutup aplikasi tidak hilang.
          await db.execute(
            'CREATE TABLE po_draf('
            'id INTEGER PRIMARY KEY AUTOINCREMENT, '
            'nama TEXT NOT NULL, '
            'harga REAL NOT NULL, '
            'qty REAL NOT NULL, '
            'jumlah REAL NOT NULL, '
            'satuan TEXT NOT NULL DEFAULT \'\', '
            'step TEXT NOT NULL DEFAULT \'\', '
            // FIX CHAIN V10: chain per baris PO aktif + dbId PO yang
            // sedang direvisi (supaya draf revisi tidak jadi PO baru
            // duplikat sesudah restart).
            'chain TEXT NOT NULL DEFAULT \'[]\', '
            'db_id_revisi INTEGER, '
            'pelanggan TEXT NOT NULL DEFAULT \'\'', '
            'nomor_wa TEXT NOT NULL DEFAULT \'\'', '
            'alamat TEXT NOT NULL DEFAULT \'\'', '
            'urutan INTEGER NOT NULL)',
          );
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await db.execute(
              'CREATE TABLE IF NOT EXISTS log_step('
              'id INTEGER PRIMARY KEY AUTOINCREMENT, '
              'item TEXT NOT NULL, '
              'rumus TEXT NOT NULL, '
              'harga REAL NOT NULL, '
              'qty REAL NOT NULL, '
              'jumlah REAL NOT NULL, '
              'dibuat_pada INTEGER NOT NULL)',
            );
            await db.execute(
              'CREATE TABLE IF NOT EXISTS pelanggan('
              'id INTEGER PRIMARY KEY AUTOINCREMENT, '
              'nama TEXT NOT NULL, '
              'terakhir_dipakai INTEGER NOT NULL)',
            );
            try {
              await db.execute(
                  "ALTER TABLE po_tersimpan ADD COLUMN pelanggan TEXT NOT NULL DEFAULT ''");
            } catch (_) {
              // Kolom sudah ada (DB pernah dibuat versi 2) -> lewati.
            }
          }
          if (oldVersion < 3) {
            await db.execute(
              'CREATE TABLE IF NOT EXISTS alias_copas('
              'id INTEGER PRIMARY KEY AUTOINCREMENT, '
              'nama_copas TEXT NOT NULL, '
              'kode_barang TEXT NOT NULL, '
              'terakhir_dipakai INTEGER NOT NULL)',
            );
          }
          if (oldVersion < 4) {
            // v4: nama barang per step. DB lama tetap jalan — kolom baru default ''.
            try {
              await db.execute(
                  "ALTER TABLE log_step ADD COLUMN nama_barang TEXT NOT NULL DEFAULT ''");
            } catch (_) {}
            try {
              await db.execute(
                  "ALTER TABLE po_item_tersimpan ADD COLUMN nama_barang TEXT NOT NULL DEFAULT ''");
            } catch (_) {}
          }
          if (oldVersion < 5) {
            // v5: pecahan Harga step CEK (Harga Acuan x/÷ Satuan). DB lama tetap jalan.
            try {
              await db.execute(
                  'ALTER TABLE log_step ADD COLUMN harga_acuan REAL NOT NULL DEFAULT 0');
            } catch (_) {}
            try {
              await db.execute(
                  'ALTER TABLE log_step ADD COLUMN satuan_angka REAL NOT NULL DEFAULT 1');
            } catch (_) {}
            try {
              await db.execute(
                  "ALTER TABLE log_step ADD COLUMN op_satuan TEXT NOT NULL DEFAULT 'x'");
            } catch (_) {}
            try {
              await db.execute(
                  'ALTER TABLE po_item_tersimpan ADD COLUMN harga_acuan REAL NOT NULL DEFAULT 0');
            } catch (_) {}
            try {
              await db.execute(
                  'ALTER TABLE po_item_tersimpan ADD COLUMN satuan_angka REAL NOT NULL DEFAULT 1');
            } catch (_) {}
            try {
              await db.execute(
                  "ALTER TABLE po_item_tersimpan ADD COLUMN op_satuan TEXT NOT NULL DEFAULT 'x'");
            } catch (_) {}
            // Isi harga_acuan lama dari harga — biar step lama tidak jadi 0 di CEK.
            await db.execute('UPDATE log_step SET harga_acuan = harga WHERE harga_acuan = 0');
            await db.execute('UPDATE po_item_tersimpan SET harga_acuan = harga WHERE harga_acuan = 0');
          }
          if (oldVersion < 6) {
            // v6: tabel barang LS + draf step CEK. DB lama tetap jalan (IF NOT EXISTS).
            await db.execute(
              'CREATE TABLE IF NOT EXISTS barang('
              'id INTEGER PRIMARY KEY AUTOINCREMENT, '
              'kode TEXT NOT NULL, '
              'nama TEXT NOT NULL, '
              'kategori TEXT NOT NULL DEFAULT \'\', '
              'harga1 TEXT NOT NULL DEFAULT \'\', '
              'satuan TEXT NOT NULL DEFAULT \'sak\', '
              'varian TEXT NOT NULL DEFAULT \'\', '
              'satuan_list TEXT NOT NULL DEFAULT \'[]\')',
            );
            await db.execute(
              'CREATE TABLE IF NOT EXISTS step_draf('
              'id INTEGER PRIMARY KEY AUTOINCREMENT, '
              'item TEXT NOT NULL, '
              'rumus TEXT NOT NULL, '
              'nama_barang TEXT NOT NULL DEFAULT \'\', '
              'harga_acuan REAL NOT NULL DEFAULT 0, '
              'satuan_angka REAL NOT NULL DEFAULT 1, '
              'op_satuan TEXT NOT NULL DEFAULT \'x\', '
              'harga REAL NOT NULL, '
              'qty REAL NOT NULL, '
              'jumlah REAL NOT NULL, '
              'satuan TEXT NOT NULL DEFAULT \'\', '
              'urutan INTEGER NOT NULL)',
            );
          }
          if (oldVersion < 7) {
            // v7: nomor_wa + dicek di po_tersimpan, satuan di item/log/step_draf, tabel po_draf (PO aktif). DB lama tetap jalan (try/catch + IF NOT EXISTS).
            try { await db.execute("ALTER TABLE po_tersimpan ADD COLUMN nomor_wa TEXT NOT NULL DEFAULT ''"); } catch (_) {}
            try { await db.execute('ALTER TABLE po_tersimpan ADD COLUMN dicek INTEGER NOT NULL DEFAULT 0'); } catch (_) {}
            try { await db.execute("ALTER TABLE po_item_tersimpan ADD COLUMN satuan TEXT NOT NULL DEFAULT ''"); } catch (_) {}
            try { await db.execute("ALTER TABLE log_step ADD COLUMN satuan TEXT NOT NULL DEFAULT ''"); } catch (_) {}
            try { await db.execute("ALTER TABLE step_draf ADD COLUMN satuan TEXT NOT NULL DEFAULT ''"); } catch (_) {}
            await db.execute(
              'CREATE TABLE IF NOT EXISTS po_draf('
              'id INTEGER PRIMARY KEY AUTOINCREMENT, '
              'nama TEXT NOT NULL, '
              'harga REAL NOT NULL, '
              'qty REAL NOT NULL, '
              'jumlah REAL NOT NULL, '
              'satuan TEXT NOT NULL DEFAULT \'\', '
              'step TEXT NOT NULL DEFAULT \'\', '
              'urutan INTEGER NOT NULL)',
            );
          }
          if (oldVersion < 8) {
            // v8: kolom namaOrang + nomorWA untuk CustomerNotifier.
            // DB lama (v7 ke bawah) tidak punya 2 kolom ini -> tambah, lalu
            // isi namaOrang dari kolom 'nama' lama supaya saran lama tidak hilang.
            // try/catch supaya kalau kolom sudah ada, tidak error.
            try { await db.execute("ALTER TABLE pelanggan ADD COLUMN namaOrang TEXT NOT NULL DEFAULT ''"); } catch (_) {}
            try { await db.execute("ALTER TABLE pelanggan ADD COLUMN nomorWA TEXT NOT NULL DEFAULT ''"); } catch (_) {}
            try {
              await db.execute("UPDATE pelanggan SET namaOrang = nama WHERE namaOrang IS NULL OR namaOrang = ''");
            } catch (_) {}
          }
          if (oldVersion < 10) {
            // v10 FIX CHAIN: DB lama (v9 ke bawah) tidak punya kolom
            // chain / db_id_revisi -> tambah, jangan hapus tabel /
            // jangan hapus data lama. Chain PO lama yang sudah
            // terlanjur tersimpan tanpa chain memang tidak bisa
            // dipulihkan (tidak pernah ditulis) -> isi ulang sekali
            // lewat edit baris PO, setelah itu tersimpan permanen.
            // Pola try/catch sama seperti v4-v9 di atas.
            try {
              await db.execute(
                  "ALTER TABLE po_item_tersimpan ADD COLUMN chain TEXT NOT NULL DEFAULT '[]'");
            } catch (_) {}
            try {
              await db.execute(
                  "ALTER TABLE step_draf ADD COLUMN chain TEXT NOT NULL DEFAULT '[]'");
            } catch (_) {}
            try {
              await db.execute(
                  "ALTER TABLE po_draf ADD COLUMN chain TEXT NOT NULL DEFAULT '[]'");
            } catch (_) {}
            try {
              await db.execute(
                  'ALTER TABLE po_draf ADD COLUMN db_id_revisi INTEGER');
            } catch (_) {}
          }
          if (oldVersion < 9) {
            // v9 FIX BUG RESTART: DB lama (v8 ke bawah) tidak punya kolom harga_list &
            // satuan_per_varian, jadi simpanBarang lama membuang Harga Varian 2+ dan satuan
            // per varian. Tambah kolomnya, jangan hapus tabel / jangan hapus data lama.
            // Harga Varian 2+ yang sudah terlanjur tersimpan di DB lama memang tidak bisa
            // dipulihkan (tidak pernah ditulis) -> isi ulang sekali lewat Update Barang,
            // setelah itu tersimpan permanen.
            try {
              await db.execute(
                  "ALTER TABLE barang ADD COLUMN harga_list TEXT NOT NULL DEFAULT '[]'");
            } catch (_) {}
            try {
              await db.execute(
                  "ALTER TABLE barang ADD COLUMN satuan_per_varian TEXT NOT NULL DEFAULT '[]'");
            } catch (_) {}
          }
          if (oldVersion < 11) {
            // v11: DB lama tidak punya kolom kode_acak & segel -> tambah,
            // jangan hapus tabel / jangan hapus data lama. PO lama yang
            // tersimpan sebelum v11 memang belum punya segel -> segel ''
            // -> dianggap masih asli sampai disimpan ulang lewat aplikasi.
            try {
              await db.execute(
                  "ALTER TABLE po_tersimpan ADD COLUMN kode_acak TEXT NOT NULL DEFAULT ''");
            } catch (_) {}
            try {
              await db.execute(
                  "ALTER TABLE po_tersimpan ADD COLUMN segel TEXT NOT NULL DEFAULT ''");
            } catch (_) {}
          }
          if (oldVersion < 12) {
            // v12: nama/WA/alamat customer ikut draf PO aktif, supaya
            // nama yang diketik sebelum PO tersimpan tidak hilang saat
            // pindah panel / tutup aplikasi. Kolom saja, data lama utuh.
            try { await db.execute("ALTER TABLE po_draf ADD COLUMN pelanggan TEXT NOT NULL DEFAULT ''"); } catch (_) {}
            try { await db.execute("ALTER TABLE po_draf ADD COLUMN nomor_wa TEXT NOT NULL DEFAULT ''"); } catch (_) {}
            try { await db.execute("ALTER TABLE po_draf ADD COLUMN alamat TEXT NOT NULL DEFAULT ''"); } catch (_) {}
          }
        });
  }

  // ===== FIX CHAIN V10: helper encode/decode chain =====
  // Chain = List<Map> {ops, angka, user, source}. Disimpan sebagai
  // JSON TEXT di 1 kolom (tidak perlu tabel baru, tidak perlu ubah
  // pemanggil). Decode selalu aman: JSON rusak / kolom belum ada /
  // nilai null -> [] (baris tetap tampil, tanpa chain).
  static String _chainKeJson(dynamic chain) {
    try {
      final list = (chain as List?) ?? [];
      return jsonEncode(
          list.map((e) => Map<String, dynamic>.from(e as Map)).toList());
    } catch (_) {
      return '[]';
    }
  }

  static List<Map<String, dynamic>> _chainDariDb(dynamic raw) {
    try {
      final dec = jsonDecode('${raw ?? '[]'}');
      if (dec is List) {
        return dec
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      }
    } catch (_) {}
    return [];
  }

  // ===== PO =====
  Future<List<Map<String, dynamic>>> muatSemuaPo() async {
    final db = await _database;
    final rows = await db.query('po_tersimpan', orderBy: 'dibuat_pada DESC');
    final hasil = <Map<String, dynamic>>[];
    for (final r in rows) {
      final items = await db.query('po_item_tersimpan',
          where: 'po_id = ?', whereArgs: [r['id']], orderBy: 'urutan ASC');
      hasil.add({
        "id": r['id'],
        "nomor": r['nomor'],
        "tanggal": r['tanggal'],
        "pelanggan": r['pelanggan'] ?? '',
        "total": (r['total'] as num).toDouble(),
        "nomorWA": r['nomor_wa'] ?? '',
        "dicek": (r['dicek'] as num?)?.toInt() ?? 0,
        // v11: garam + segel ikut dimuat (DB lama -> '' / '').
        "kodeAcak": r['kode_acak'] ?? '',
        "segel": r['segel'] ?? '',
        "items": items
            .map((e) => {
                  "item": e['item'],
                  "rumus": e['rumus'],
                  "namaBarang": e['nama_barang'] ?? '',
                  "hargaAcuan": (e['harga_acuan'] as num?)?.toDouble() ?? (e['harga'] as num?)?.toDouble() ?? 0,
                  "satuanAngka": (e['satuan_angka'] as num?)?.toDouble() ?? 1,
                  "opSatuan": e['op_satuan'] ?? 'x',
                  "harga": (e['harga'] as num).toDouble(),
                  "qty": (e['qty'] as num).toDouble(),
                  "jumlah": (e['jumlah'] as num).toDouble(),
                  "satuan": e['satuan'] ?? '',
                  // FIX CHAIN V10: chain ikut dimuat. Dulu kunci ini
                  // tidak ada -> _poKeIndex/_muatPO membaca chain []
                  // -> total PO hitung ulang tanpa POT sesudah restart.
                  "chain": _chainDariDb(e['chain']),
                })
            .toList(),
      });
    }
    return hasil;
  }

  Future<int> simpanPoBaru({
    required String nomor,
    required String tanggal,
    required String pelanggan,
    required double total,
    required List<Map<String, dynamic>> items,
    String nomorWA = '',
    bool dicek = false,
    String kodeAcak = '',
    String segel = '',
  }) async {
    final db = await _database;
    final id = await db.insert('po_tersimpan', {
      'nomor': nomor,
      'tanggal': tanggal,
      'pelanggan': pelanggan,
      'total': total,
      'nomor_wa': nomorWA,
      'dicek': dicek ? 1 : 0,
      'kode_acak': kodeAcak,
      'segel': segel,
      'dibuat_pada': DateTime.now().millisecondsSinceEpoch,
    });
    await _tulisItems(db, id, items);
    return id;
  }

  Future<void> updatePo({
    required int id,
    required String tanggal,
    required String pelanggan,
    required double total,
    required List<Map<String, dynamic>> items,
    String nomorWA = '',
    bool dicek = false,
    String kodeAcak = '',
    String segel = '',
  }) async {
    final db = await _database;
    await db.update(
        'po_tersimpan',
        {'tanggal': tanggal, 'pelanggan': pelanggan, 'total': total, 'nomor_wa': nomorWA, 'dicek': dicek ? 1 : 0, 'kode_acak': kodeAcak, 'segel': segel},
        where: 'id = ?', whereArgs: [id]);
    await db.delete('po_item_tersimpan', where: 'po_id = ?', whereArgs: [id]);
    await _tulisItems(db, id, items);
  }
  Future<void> hapusPo(int id) async {
    final db = await _database;
    await db.delete('po_item_tersimpan', where: 'po_id = ?', whereArgs: [id]);
    await db.delete('po_tersimpan', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> _tulisItems(
      Database db, int poId, List<Map<String, dynamic>> items) async {
    for (var k = 0; k < items.length; k++) {
      final e = items[k];
      await db.insert('po_item_tersimpan', {
        'po_id': poId,
        'item': "${e["item"]}",
        'rumus': "${e["rumus"] ?? ""}",
        'nama_barang': "${e["namaBarang"] ?? ""}",
        'harga_acuan': (e["hargaAcuan"] as num?)?.toDouble() ?? (e["harga"] as num?)?.toDouble() ?? 0,
        'satuan_angka': (e["satuanAngka"] as num?)?.toDouble() ?? 1,
        'op_satuan': "${e["opSatuan"] ?? "x"}",
        'harga': (e["harga"] as num?)?.toDouble() ?? 0,
        'qty': (e["qty"] as num?)?.toDouble() ?? 0,
        'jumlah': (e["jumlah"] as num?)?.toDouble() ?? 0,
        'satuan': "${e["satuan"] ?? ''}",
        // FIX CHAIN V10: chain ikut ditulis. Dulu kunci 'chain' dari
        // pemanggil dibuang di sini -> hilang sesudah restart.
        'chain': _chainKeJson(e["chain"]),
        'urutan': k,
      });
    }
  }

  // ===== LOG STEP (Riwayat) =====
  Future<int> tambahLogStep({
    required String item,
    required String rumus,
    String namaBarang = '',
    double hargaAcuan = 0,
    double satuanAngka = 1,
    String opSatuan = 'x',
    required double harga,
    required double qty,
    required double jumlah,
    String satuan = '',
  }) async {
    final db = await _database;
    return db.insert('log_step', {
      'item': item,
      'rumus': rumus,
      'nama_barang': namaBarang,
      'harga_acuan': hargaAcuan,
      'satuan_angka': satuanAngka,
      'op_satuan': opSatuan,
      'harga': harga,
      'qty': qty,
      'jumlah': jumlah,
      'satuan': satuan,
      'dibuat_pada': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<List<Map<String, dynamic>>> muatLogStep() async {
    final db = await _database;
    final rows = await db.query('log_step', orderBy: 'dibuat_pada DESC');
    return rows.map((r) {
      final dt = DateTime.fromMillisecondsSinceEpoch(
          (r['dibuat_pada'] as num).toInt());
      return {
        "id": r['id'],
        "item": r['item'],
        "rumus": r['rumus'],
        "namaBarang": r['nama_barang'] ?? '',
        "hargaAcuan": (r['harga_acuan'] as num?)?.toDouble() ?? (r['harga'] as num?)?.toDouble() ?? 0,
        "satuanAngka": (r['satuan_angka'] as num?)?.toDouble() ?? 1,
        "opSatuan": r['op_satuan'] ?? 'x',
        "harga": (r['harga'] as num).toDouble(),
        "qty": (r['qty'] as num).toDouble(),
        "jumlah": (r['jumlah'] as num).toDouble(),
        "satuan": r['satuan'] ?? '',
        "tanggal":
            "${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')} ${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}",
      };
    }).toList();
  }

  Future<void> hapusLogStep(int id) async {
    final db = await _database;
    await db.delete('log_step', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> hapusSemuaLogStep() async {
    final db = await _database;
    await db.delete('log_step');
  }

  // ===== CACHE PELANGGAN (untuk saran otomatis) =====
  Future<List<String>> muatPelanggan() async {
    final db = await _database;
    final rows = await db.query('pelanggan',
        orderBy: 'terakhir_dipakai DESC', limit: 50);
    return rows.map((r) {
      final namaOrang = "${r['namaOrang'] ?? ''}".trim();
      if (namaOrang.isNotEmpty) return namaOrang;
      return "${r['nama'] ?? ''}";
    }).toList();
  }

  Future<void> simpanPelanggan(String nama) async {
    final v = nama.trim();
    if (v.isEmpty) return;
    final db = await _database;
    final skrg = DateTime.now().millisecondsSinceEpoch;
    final ada = await db.query('pelanggan',
        where: 'LOWER(nama) = ?', whereArgs: [v.toLowerCase()]);
    if (ada.isEmpty) {
      await db.insert('pelanggan',
          {'nama': v, 'namaOrang': v, 'nomorWA': '', 'terakhir_dipakai': skrg});
    } else {
      await db.update('pelanggan', {'terakhir_dipakai': skrg},
          where: 'id = ?', whereArgs: [ada.first['id']]);
    }
  }

  // ===== DATA PELANGGAN (dipakai CustomerNotifier di customer_provider.dart) =====
  // Signature persis seperti yang dipanggil provider:
  //   muatDataPelanggan() -> List<Map<String, String>> {id, namaOrang, nomorWA}
  //   simpanDataPelanggan({id, namaOrang, nomorWA})
  //   hapusDataPelanggan({id, namaOrang})
  // Kolom 'id' di SQLite adalah INTEGER PRIMARY KEY, jadi id String dari
  // provider (microsecondsSinceEpoch, isinya angka) dikonversi ke int.
  // Kolom 'nama' lama tetap diisi = namaOrang, supaya muatPelanggan() lama
  // yang dipakai home_daftar_po tetap membaca daftar yang sama.
  Future<List<Map<String, String>>> muatDataPelanggan() async {
    final db = await _database;
    final rows = await db.query('pelanggan', orderBy: 'terakhir_dipakai DESC');
    return rows.map((r) {
      final namaOrang = "${r['namaOrang'] ?? ''}".trim();
      final namaLama = "${r['nama'] ?? ''}".trim();
      return <String, String>{
        'id': '${r['id'] ?? ''}',
        'namaOrang': namaOrang.isNotEmpty ? namaOrang : namaLama,
        'nomorWA': '${r['nomorWA'] ?? ''}',
      };
    }).toList();
  }

  Future<void> simpanDataPelanggan({
    required String id,
    required String namaOrang,
    required String nomorWA,
  }) async {
    final namaTrim = namaOrang.trim();
    if (namaTrim.isEmpty) return;
    final db = await _database;
    final skrg = DateTime.now().millisecondsSinceEpoch;
    final idInt = int.tryParse(id.trim());
    final data = <String, Object?>{
      'nama': namaTrim,
      'namaOrang': namaTrim,
      'nomorWA': nomorWA.trim(),
      'terakhir_dipakai': skrg,
    };
    if (idInt != null) data['id'] = idInt;
    // Cari dulu by id / namaOrang -> update, supaya tidak duplikat.
    final ada = await db.query('pelanggan',
        where: idInt != null
            ? 'id = ? OR LOWER(namaOrang) = ? OR LOWER(nama) = ?'
            : 'LOWER(namaOrang) = ? OR LOWER(nama) = ?',
        whereArgs: idInt != null
            ? [idInt, namaTrim.toLowerCase(), namaTrim.toLowerCase()]
            : [namaTrim.toLowerCase(), namaTrim.toLowerCase()]);
    if (ada.isEmpty) {
      await db.insert('pelanggan', data,
          conflictAlgorithm: ConflictAlgorithm.replace);
    } else {
      await db.update('pelanggan', data,
          where: 'id = ?', whereArgs: [ada.first['id']]);
    }
  }

  Future<void> hapusDataPelanggan({
    required String id,
    required String namaOrang,
  }) async {
    final db = await _database;
    final namaTrim = namaOrang.trim();
    final idInt = int.tryParse(id.trim());
    if (idInt != null) {
      await db.delete('pelanggan', where: 'id = ?', whereArgs: [idInt]);
    }
    if (namaTrim.isNotEmpty) {
      await db.delete('pelanggan',
          where: 'LOWER(namaOrang) = ? OR LOWER(nama) = ?',
          whereArgs: [namaTrim.toLowerCase(), namaTrim.toLowerCase()]);
    }
  }

  // ===== ALIAS COPAS (nama copasan -> kode barang LS) =====
  Future<Map<String, String>> muatAliasCopas() async {
    final db = await _database;
    final rows = await db.query('alias_copas', orderBy: 'terakhir_dipakai DESC');
    return {for (final r in rows) "${r['nama_copas']}": "${r['kode_barang']}"};
  }

  Future<void> simpanAliasCopas(
      {required String namaCopas, required String kodeBarang}) async {
    final kunci = namaCopas.trim().toLowerCase();
    if (kunci.isEmpty || kodeBarang.isEmpty) return;
    final db = await _database;
    final skrg = DateTime.now().millisecondsSinceEpoch;
    final ada = await db.query('alias_copas',
        where: 'nama_copas = ?', whereArgs: [kunci]);
    if (ada.isEmpty) {
      await db.insert('alias_copas',
          {'nama_copas': kunci, 'kode_barang': kodeBarang, 'terakhir_dipakai': skrg});
    } else {
      await db.update('alias_copas',
          {'kode_barang': kodeBarang, 'terakhir_dipakai': skrg},
          where: 'id = ?', whereArgs: [ada.first['id']]);
    }
  }

  // ===== BARANG LS (daftar barang — dulu cuma memori, sekarang tersimpan) =====
  Future<List<Map<String, dynamic>>> muatBarang() async {
    final db = await _database;
    final rows = await db.query('barang', orderBy: 'id ASC');
    return rows.map((r) {
      List satuanList = [];
      try {
        final dec = jsonDecode("${r['satuan_list'] ?? '[]'}");
        if (dec is List) satuanList = dec;
      } catch (_) {}
      // FIX RESTART (v9): baca harga per varian + satuan per varian. Kolom lama (DB v8
      // ke bawah) tidak punya kolom ini -> fallback '[]', form edit lalu pakai jalur lama
      // (Varian 1 = harga1).
      List hargaList = [];
      try {
        final dec = jsonDecode("${r['harga_list'] ?? '[]'}");
        if (dec is List) hargaList = dec;
      } catch (_) {}
      List satuanPerVarian = [];
      try {
        final dec = jsonDecode("${r['satuan_per_varian'] ?? '[]'}");
        if (dec is List) satuanPerVarian = dec;
      } catch (_) {}
      return {
        "kode": "${r['kode'] ?? ''}",
        "nama": "${r['nama'] ?? ''}",
        "kategori": "${r['kategori'] ?? ''}",
        "harga1": "${r['harga1'] ?? ''}",
        "satuan": "${r['satuan'] ?? 'sak'}",
        "varian": "${r['varian'] ?? ''}",
        "satuanList": satuanList,
        "hargaList": hargaList,
        "satuanPerVarian": satuanPerVarian,
      };
    }).toList();
  }

  Future<void> simpanBarang(List<Map<String, dynamic>> items) async {
    final db = await _database;
    // FIX RESTORE (2026-12-18): hapus + tulis ulang dalam SATU transaksi,
    // supaya tidak bisa disela penulisan lain di tengah jalan (auto-save
    // vs restore) yang membuat tabel barang tertinggal sebagian.
    await db.transaction((txn) async {
      await txn.delete('barang');
      for (final it in items) {
        await txn.insert('barang', {
          'kode': "${it["kode"] ?? ''}",
          'nama': "${it["nama"] ?? ''}",
          'kategori': "${it["kategori"] ?? ''}",
          'harga1': "${it["harga1"] ?? ''}",
          'satuan': "${it["satuan"] ?? 'sak'}",
          'varian': "${it["varian"] ?? ''}",
          'satuan_list': jsonEncode(it["satuanList"] ?? []),
          // FIX RESTART (v9): simpan harga per varian + satuan per varian.
          // Tanpa 2 baris ini, form (memori) benar tapi DB hanya simpan harga1,
          // sehingga setelah restart Varian 2 dibaca harga '' -> 0.
          'harga_list': jsonEncode(it["hargaList"] ?? []),
          'satuan_per_varian': jsonEncode(it["satuanPerVarian"] ?? []),
        });
      }
    });
  }

  // ===== DRAF STEP CEK (step yang sedang dikerjakan — anti-hilang) =====
  Future<List<Map<String, dynamic>>> muatStepDraf() async {
    final db = await _database;
    final rows = await db.query('step_draf', orderBy: 'urutan ASC');
    return rows.map((r) => {
          "item": "${r['item'] ?? ''}",
          "rumus": "${r['rumus'] ?? ''}",
          "namaBarang": "${r['nama_barang'] ?? ''}",
          "hargaAcuan": (r['harga_acuan'] as num?)?.toDouble() ?? (r['harga'] as num?)?.toDouble() ?? 0,
          "satuanAngka": (r['satuan_angka'] as num?)?.toDouble() ?? 1,
          "opSatuan": "${r['op_satuan'] ?? 'x'}",
          "harga": (r['harga'] as num?)?.toDouble() ?? 0,
          "qty": (r['qty'] as num?)?.toDouble() ?? 0,
          "jumlah": (r['jumlah'] as num?)?.toDouble() ?? 0,
          "satuan": "${r['satuan'] ?? '' }",
          // FIX CHAIN V10: chain step CEK ikut dimuat.
          "chain": _chainDariDb(r['chain']),
        }).toList();
  }

  Future<void> simpanStepDraf(List<Map<String, dynamic>> items) async {
    final db = await _database;
    await db.delete('step_draf');
    var urutan = 0;
    for (final it in items) {
      await db.insert('step_draf', {
        'item': "${it["item"] ?? ''}",
        'rumus': "${it["rumus"] ?? ''}",
        'nama_barang': "${it["namaBarang"] ?? ''}",
        'harga_acuan': (it["hargaAcuan"] as num?)?.toDouble() ?? (it["harga"] as num?)?.toDouble() ?? 0,
        'satuan_angka': (it["satuanAngka"] as num?)?.toDouble() ?? 1,
        'op_satuan': "${it["opSatuan"] ?? 'x'}",
        'harga': (it["harga"] as num?)?.toDouble() ?? 0,
        'qty': (it["qty"] as num?)?.toDouble() ?? 0,
        'jumlah': (it["jumlah"] as num?)?.toDouble() ?? 0,
        'satuan': "${it["satuan"] ?? ''}",
        // FIX CHAIN V10: chain step CEK ikut ditulis.
        'chain': _chainKeJson(it["chain"]),
        'urutan': urutan++,
      });
    }
  }
  // ===== PO DRAF (PO aktif / PO Recent, belum jadi PO tersimpan) =====
  // PO aktif disimpan terpisah dari step CEK, biar tutup/buka kalkulator tidak hilang.
  Future<List<Map<String, dynamic>>> muatPoDraf() async {
    final db = await _database;
    final rows = await db.query('po_draf', orderBy: 'urutan ASC');
    return rows.map((r) => {
      'nama': r['nama'] ?? '',
      'harga': (r['harga'] as num?)?.toDouble() ?? 0,
      'qty': (r['qty'] as num?)?.toDouble() ?? 0,
      'jumlah': (r['jumlah'] as num?)?.toDouble() ?? 0,
      'satuan': r['satuan'] ?? '',
      'step': r['step'] ?? '',
      // FIX CHAIN V10: chain PO aktif + tautan revisi ikut dimuat.
      'chain': _chainDariDb(r['chain']),
      'dbIdRevisi': (r['db_id_revisi'] as num?)?.toInt(),
      'pelanggan': r['pelanggan'] ?? '',
      'nomorWA': r['nomor_wa'] ?? '',
      'alamat': r['alamat'] ?? '',
    }).toList();
  }
  Future<void> simpanPoDraf(List<Map<String, dynamic>> items,
      {String pelanggan = '', String nomorWA = '', String alamat = ''}) async {
    final db = await _database;
    await db.transaction((txn) async {
      await txn.delete('po_draf');
      // Baris meta: nama customer draf tetap tersimpan walau belum ada
      // baris barang. Baris ini dikenali pemanggil dari nama kosong +
      // qty/harga 0 dan tidak ditampilkan sebagai barang.
      final baris = items.isEmpty &&
              (pelanggan.isNotEmpty || nomorWA.isNotEmpty || alamat.isNotEmpty)
          ? <Map<String, dynamic>>[
              {'nama': '', 'harga': 0, 'qty': 0, 'jumlah': 0}
            ]
          : items;
      for (var i = 0; i < baris.length; i++) {
        final it = baris[i];
        await txn.insert('po_draf', {
          'nama': it['nama'] ?? '',
          'harga': (it['harga'] as num?)?.toDouble() ?? 0,
          'qty': (it['qty'] as num?)?.toDouble() ?? 0,
          'jumlah': (it['jumlah'] as num?)?.toDouble() ?? 0,
          'satuan': it['satuan'] ?? '',
          'step': it['step'] ?? '',
          // FIX CHAIN V10: chain PO aktif + tautan revisi ikut ditulis.
          'chain': _chainKeJson(it['chain']),
          'db_id_revisi': (it['dbIdRevisi'] as num?)?.toInt(),
          'pelanggan': pelanggan,
          'nomor_wa': nomorWA,
          'alamat': alamat,
          'urutan': i,
        });
      }
    });
  }

  // ===== FIX PO2 TIMPA PO1 (TAMBAHAN, tidak mengubah fungsi lain) =====
  // Draf PO aktif HARUS dibersihkan setelah PO tersimpan. Kalau tidak,
  // PO berikutnya mulai dengan isi PO lama -> merge / timpa.
  Future<void> hapusPoDraf() async {
    final db = await _database;
    await db.delete('po_draf');
  }

  // Dipakai pemanggil SEBELUM simpan untuk memutuskan insert vs update
  // dari nomor, bukan dari ingatan variabel yang bisa basi.
  Future<bool> sudahAdaNomorPo(String nomor) async {
    final db = await _database;
    final rows = await db.query('po_tersimpan',
        columns: ['id'], where: 'nomor = ?', whereArgs: [nomor], limit: 1);
    return rows.isNotEmpty;
  }

  Future<void> close() async {
    final f = _dbFuture;
    _dbFuture = null;
    if (f == null) return;
    final db = await f;
    if (db.isOpen) await db.close();
  }
}
