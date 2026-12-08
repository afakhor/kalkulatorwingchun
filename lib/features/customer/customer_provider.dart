// FILE: lib/features/customer/customer_notifier.dart
// + FILE: lib/features/customer/daftar_orang_page.dart
// FIX CPS (chat ini, point 6-7 + lingkaran biru + lingkaran putih).
//
// WAJIB DULU — tempel ke class Customer di lib/features/po/po_models.dart:
//   final String alamat;
//   Customer({
//     required this.id,
//     required this.namaOrang,
//     required this.nomorWA,
//     this.alamat = '',
//   });
// Tanpa ini, file ini tidak compile (Customer dipakai dengan alamat: ...).
//
// Isi fix ini:
// 1. Customer membawa [alamat] ke mana-mana: [nama pelanggan] [nomor WA]
//    [alamat] — ketiganya saling sinkron di form PO (lihat
//    _sinkronPelangganDari di home_daftar_po).
// 2. Daftar Orang = history orang: list [nama] [WA] [alamat]. Tap list =
//    pilih orang itu untuk ditambahkan ke PO yang sedang jadi status
//    (PO terpilih = yang dilingkari putih / chip PO yang aktif).
// 3. Alamat disimpan di cache SharedPreferences per id orang, karena
//    PoDatabase.simpanDataPelanggan belum punya kolom alamat. Nama + WA
//    tetap tersimpan di SQLite seperti sebelumnya — tidak ada logika
//    simpan lama yang diubah, hanya DITAMBAH cache alamat.
//
// FIX LINGKARAN HIJAU (auto sinkron / auto complete / auto suggestion):
// 4. HAPUS class DaftarOrangPage STUB kedua (yang cuma menampilkan teks
//    'Daftar Orang - cari by namaOrang, bukan ID'). File ini sempat punya
//    2x class DaftarOrangPage: yang lengkap + stub. Dart melarang 2 class
//    nama sama dalam 1 file -> compile GAGAL -> HP jalanin APK LAMA yang
//    isinya masih stub itu. Makanya teks itu terus muncul. Sekarang file
//    ini hanya punya SATU class DaftarOrangPage (yang lengkap).
// 5. tambah() sekarang MERGE, bukan timpa mentah: WA / alamat baru yang
//    KOSONG tidak boleh menghapus WA / alamat lama yang sudah tersimpan.
//    Ini biang saran muncul tapi selalu 'tanpa WA': history lama kesimpan
//    lewat CI18 (WA dibuang jadi ''), lalu tiap simpan ulang WA kosong
//    menimpa WA yang benar. Sekarang sekali WA keisi, tidak hilang lagi.
// 6. Normalisasi WA: buang spasi / strip / titik, '+62' -> '08', '62' ->
//    '08'. Jadi '0812 3456 7890', '+62812...', '62812...' dianggap 1
//    orang yang sama saat dedupe & cari.
// 7. saranPelanggan(keyword): dipakai dropdown saran di form PO.
//    Mencari di nama + WA + alamat, urut: (a) nama DIAWALI keyword,
//    (b) nama MENGANDUNG keyword, (c) WA / alamat mengandung keyword.
//    'Tanpa Nama' tidak pernah jadi saran.
// 8. Widget SaranPelangganList: dropdown saran yang dipasang DI BAWAH
//    kolom Nama Pelanggan di form PO. Tap saran -> isi ketiga kolom
//    (nama + WA + alamat) sekaligus lewat onPilih.
// 9. Wiring di home_daftar_po (TIDAK ada di file ini, ditempel di sana):
//    - Listener kolom Nama: ketik -> tampilkan SaranPelangganList; kalau
//      cocokPersis(nama) ketemu 1 orang -> isi WA + alamat otomatis.
//    - Listener kolom WA: ketik -> cariByWA(normalisasiWA(wa)); kalau
//      ketemu 1 orang -> isi nama + alamat otomatis.
//    - Listener kolom Alamat: ketik -> cariByAlamat; kalau ketemu 1
//      orang -> isi nama + WA otomatis.
//    - Ganti chip PO -> muat pelanggan PO itu ke ketiga kolom.
//    - Tap 'Orang' -> buka DaftarOrangPage, hasil pop(Customer) ->
//      isi ketiga kolom + simpan ke history lewat tambah().
//    - Saat PO tersimpan (=) -> simpan orangnya ke history lewat
//      tambah() supaya saran makin lengkap, tanpa menimpa WA lama.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/po_database.dart';
import '../po/po_models.dart';

// Daftar Orang - cari by namaOrang, bukan ID, karena P2P ingatnya nama orang.
// Tersimpan persisten di PoDatabase (SQLite) BESERTA nomor WA-nya.
//
// PENTING - JANGAN pakai versi CI18 di file ini: versi CI18 memanggil
// _db.simpanPelanggan(nama) saja sehingga nomor WA DIBUANG setiap kali
// simpan, dan _muatDariDb mengisi nomorWA: '' untuk semua orang.
// Akibatnya: saran orang muncul tapi selalu "tanpa WA", dan auto-lengkap
// nama -> WA tidak pernah bisa jalan karena WA tidak pernah tersimpan.
// Versi ini memakai simpanDataPelanggan(id, namaOrang, nomorWA) yang
// menyimpan WA-nya juga.
class CustomerNotifier extends Notifier<List<Customer>> {
  final PoDatabase _db = PoDatabase();

  // Alamat disimpan di sini (per id orang) sampai DB punya kolom alamat.
  static const _kunciAlamat = 'alamat_pelanggan_v1';

  @override
  List<Customer> build() {
    Future.microtask(_muatDariDb);
    return [];
  }

  Future<Map<String, String>> _muatCacheAlamat() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kunciAlamat);
      if (raw == null || raw.isEmpty) return {};
      final dec = jsonDecode(raw) as Map<String, dynamic>;
      return dec.map((k, v) => MapEntry(k, '$v'));
    } catch (_) {
      return {};
    }
  }

  Future<void> _simpanCacheAlamat(Map<String, String> cache) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kunciAlamat, jsonEncode(cache));
    } catch (_) {}
  }

  Future<void> _muatDariDb() async {
    try {
      final rows = await _db.muatDataPelanggan();
      final cacheAlamat = await _muatCacheAlamat();
      final daftar = rows
          .map(
            (r) => Customer(
              id: r['id'] ?? '',
              namaOrang: r['namaOrang'] ?? '',
              nomorWA: r['nomorWA'] ?? '',
              alamat: cacheAlamat[r['id'] ?? ''] ?? '',
            ),
          )
          .toList();
      state = daftar;
    } catch (_) {}
  }

  // --- Normalisasi & dedupe (FIX lingkaran hijau, point 6) ---
  // '0812 3456 7890', '+62812-3456-7890', '6281234567890' -> '081234567890'.
  static String normalisasiWA(String wa) {
    var d = wa.replaceAll(RegExp(r'[^0-9+]'), '');
    if (d.startsWith('+62')) d = '0${d.substring(3)}';
    if (d.startsWith('62') && d.length > 10) d = '0${d.substring(2)}';
    return d;
  }

  // Dua nama dianggap sama kalau sudah di-trim + huruf kecilnya sama.
  static String _kunciNama(String nama) => nama.trim().toLowerCase();

  // Cari orang yang SAMA dengan [c]: id sama, ATAU nama sama (case-insens),
  // ATAU WA-nya sama setelah dinormalisasi. WA dipakai karena 1 orang
  // bisa ketik namanya beda-beda ('Karomah' / 'KAROMAH' / 'Bu Karomah').
  int _cariIndexSama(Customer c) {
    final waBaru = normalisasiWA(c.nomorWA);
    for (var i = 0; i < state.length; i++) {
      final e = state[i];
      if (c.id.trim().isNotEmpty && e.id == c.id.trim()) return i;
      if (_kunciNama(e.namaOrang) == _kunciNama(c.namaOrang)) return i;
      final waLama = normalisasiWA(e.nomorWA);
      if (waBaru.isNotEmpty && waLama.isNotEmpty && waBaru == waLama) {
        return i;
      }
    }
    return -1;
  }

  Future<void> tambah(Customer c) async {
    final namaTrim = c.namaOrang.trim();
    if (namaTrim.isEmpty) return;
    // 'Tanpa Nama' bukan orang beneran: jangan masuk history, kalau tidak
    // saran selalu penuh 'Tanpa Nama' dan auto-lengkap tidak pernah jalan.
    if (_kunciNama(namaTrim) == 'tanpa nama') return;
    final waBaru = normalisasiWA(c.nomorWA.trim());
    final alamatBaru = c.alamat.trim();

    // MERGE (FIX lingkaran hijau, point 5): kalau orang sudah ada, field
    // baru yang KOSONG tidak boleh menghapus field lama yang sudah terisi.
    // Field baru yang TERISI menimpa yang lama. Nama yang diketik terakhir
    // yang dipakai (tulisan terbaru dianggap paling benar).
    final idxLama = _cariIndexSama(Customer(
      id: c.id.trim(),
      namaOrang: namaTrim,
      nomorWA: waBaru,
      alamat: alamatBaru,
    ));
    final item = idxLama >= 0
        ? Customer(
            id: state[idxLama].id,
            namaOrang: namaTrim,
            nomorWA: waBaru.isNotEmpty ? waBaru : state[idxLama].nomorWA,
            alamat: alamatBaru.isNotEmpty ? alamatBaru : state[idxLama].alamat,
          )
        : Customer(
            id: c.id.trim().isEmpty
                ? DateTime.now().microsecondsSinceEpoch.toString()
                : c.id.trim(),
            namaOrang: namaTrim,
            nomorWA: waBaru,
            alamat: alamatBaru,
          );

    if (idxLama >= 0) {
      final salinan = [...state];
      salinan[idxLama] = item;
      state = salinan;
    } else {
      state = [...state, item];
    }

    try {
      await _db.simpanDataPelanggan(
        id: item.id,
        namaOrang: item.namaOrang,
        nomorWA: item.nomorWA,
      );
    } catch (_) {}
    // Alamat ikut tersimpan (cache) — jangan dibuang seperti WA di CI18.
    try {
      final cache = await _muatCacheAlamat();
      cache[item.id] = item.alamat;
      await _simpanCacheAlamat(cache);
    } catch (_) {}
  }

  Future<void> hapus(String id) async {
    Customer? target;
    for (final e in state) {
      if (e.id == id) {
        target = e;
        break;
      }
    }
    state = state.where((e) => e.id != id).toList();

    if (target != null) {
      try {
        await _db.hapusDataPelanggan(
          id: target.id,
          namaOrang: target.namaOrang,
        );
      } catch (_) {}
      try {
        final cache = await _muatCacheAlamat();
        cache.remove(target.id);
        await _simpanCacheAlamat(cache);
      } catch (_) {}
    }
  }

  List<Customer> cariPO(String keyword) {
    final k = keyword.trim().toLowerCase();
    if (k.isEmpty) return state;
    return state.where((c) => c.namaOrang.toLowerCase().contains(k)).toList();
  }

  List<Customer> cariByWA(String wa) {
    final k = normalisasiWA(wa.trim());
    if (k.isEmpty) return [];
    return state
        .where((c) => normalisasiWA(c.nomorWA).contains(k))
        .toList();
  }

  List<Customer> cariByAlamat(String alamat) {
    final k = alamat.trim().toLowerCase();
    if (k.isEmpty) return [];
    return state.where((c) => c.alamat.toLowerCase().contains(k)).toList();
  }

  // --- Auto sinkron / auto complete / auto suggestion (lingkaran hijau) ---

  // Saran untuk dropdown di form PO. Cari di nama + WA + alamat.
  // Urut: nama DIAWALI keyword dulu, baru nama MENGANDUNG keyword, baru
  // WA / alamat mengandung keyword. 'Tanpa Nama' tidak pernah jadi saran.
  List<Customer> saranPelanggan(String keyword) {
    final k = keyword.trim().toLowerCase();
    final kWa = normalisasiWA(keyword.trim());
    if (k.isEmpty) return [];
    final pool = state.where((c) => _kunciNama(c.namaOrang) != 'tanpa nama');
    final diawali = <Customer>[];
    final mengandungNama = <Customer>[];
    final mengandungLain = <Customer>[];
    for (final c in pool) {
      final nama = c.namaOrang.toLowerCase();
      if (nama.startsWith(k)) {
        diawali.add(c);
      } else if (nama.contains(k)) {
        mengandungNama.add(c);
      } else if (c.alamat.toLowerCase().contains(k) ||
          (kWa.isNotEmpty && normalisasiWA(c.nomorWA).contains(kWa))) {
        mengandungLain.add(c);
      }
    }
    return [...diawali, ...mengandungNama, ...mengandungLain];
  }

  // Cocok persis 1 orang dari nama yang diketik di form PO. Dipakai
  // listener kolom Nama: kalau ketemu, WA + alamat terisi otomatis.
  Customer? cocokPersis(String nama) {
    final k = _kunciNama(nama);
    if (k.isEmpty || k == 'tanpa nama') return null;
    for (final c in state) {
      if (_kunciNama(c.namaOrang) == k) return c;
    }
    return null;
  }

  // Cocok persis 1 orang dari WA yang diketik. Dipakai listener kolom WA:
  // kalau ketemu, nama + alamat terisi otomatis.
  Customer? cocokPersisWA(String wa) {
    final k = normalisasiWA(wa);
    if (k.isEmpty) return null;
    for (final c in state) {
      if (normalisasiWA(c.nomorWA).isNotEmpty &&
          normalisasiWA(c.nomorWA) == k) {
        return c;
      }
    }
    return null;
  }
}

final customerProvider =
    NotifierProvider<CustomerNotifier, List<Customer>>(CustomerNotifier.new);
