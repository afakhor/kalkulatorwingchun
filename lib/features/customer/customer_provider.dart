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

  Future<void> tambah(Customer c) async {
    final namaTrim = c.namaOrang.trim();
    if (namaTrim.isEmpty) return;
    final item = Customer(
      id: c.id.trim().isEmpty
          ? DateTime.now().microsecondsSinceEpoch.toString()
          : c.id.trim(),
      namaOrang: namaTrim,
      nomorWA: c.nomorWA.trim(),
      alamat: c.alamat.trim(),
    );

    final idxLama = state.indexWhere(
      (e) => e.id == item.id || e.namaOrang.toLowerCase() == namaTrim.toLowerCase(),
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
    final k = wa.trim();
    if (k.isEmpty) return [];
    return state.where((c) => c.nomorWA.trim().contains(k)).toList();
  }

  List<Customer> cariByAlamat(String alamat) {
    final k = alamat.trim().toLowerCase();
    if (k.isEmpty) return [];
    return state.where((c) => c.alamat.toLowerCase().contains(k)).toList();
  }
}

final customerProvider =
    NotifierProvider<CustomerNotifier, List<Customer>>(CustomerNotifier.new);

// ==========================================================================
// Daftar Orang — history [nama pelanggan] [nomor WA] [alamat].
// Tap list = pilih orang itu untuk ditambahkan ke PO yang sedang jadi
// status (PO terpilih = yang dilingkari putih / chip PO yang aktif).
// Halaman ini hanya MEMILIH + MENAMBAH orang; tidak membuat PO baru,
// tidak mengubah logika PO apa pun.
// ==========================================================================
class DaftarOrangPage extends ConsumerStatefulWidget {
  const DaftarOrangPage({super.key});

  @override
  ConsumerState<DaftarOrangPage> createState() => _DaftarOrangPageState();
}

class _DaftarOrangPageState extends ConsumerState<DaftarOrangPage> {
  final _cariC = TextEditingController();
  final _namaC = TextEditingController();
  final _waC = TextEditingController();
  final _alamatC = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _cariC.dispose();
    _namaC.dispose();
    _waC.dispose();
    _alamatC.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final daftar = ref.watch(customerProvider);
    final q = _query.trim().toLowerCase();
    final tampil = q.isEmpty
        ? daftar
        : daftar.where((c) {
            return c.namaOrang.toLowerCase().contains(q) ||
                c.nomorWA.toLowerCase().contains(q) ||
                c.alamat.toLowerCase().contains(q);
          }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Daftar Orang'),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Cari history orang: ketik nama / WA / alamat.
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _cariC,
              decoration: const InputDecoration(
                hintText: 'Cari nama / WA / alamat...',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          // Tambah orang baru ke history: [nama] [WA] [alamat].
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _namaC,
                        decoration: const InputDecoration(
                          labelText: 'Nama Pelanggan',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _waC,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Nomor WA (08...)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _alamatC,
                  decoration: const InputDecoration(
                    labelText: 'Alamat',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.person_add, size: 18),
                    label: const Text('Tambah Orang'),
                    onPressed: () {
                      final nama = _namaC.text.trim();
                      if (nama.isEmpty) return;
                      ref.read(customerProvider.notifier).tambah(Customer(
                            id: '',
                            namaOrang: nama,
                            nomorWA: _waC.text.trim(),
                            alamat: _alamatC.text.trim(),
                          ));
                      _namaC.clear();
                      _waC.clear();
                      _alamatC.clear();
                    },
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Text(
              'Tap list untuk pilih orang ini ke PO yang sedang jadi status.',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ),
          // History orang: tiap baris = [nama] [nomor WA] [alamat].
          Expanded(
            child: tampil.isEmpty
                ? const Center(
                    child: Text('Belum ada orang. Tambah di atas.'),
                  )
                : ListView.builder(
                    itemCount: tampil.length,
                    itemBuilder: (_, i) {
                      final c = tampil[i];
                      return ListTile(
                        leading: CircleAvatar(
                          child: Text(
                            c.namaOrang.isEmpty
                                ? '?'
                                : c.namaOrang[0].toUpperCase(),
                          ),
                        ),
                        // Tap list = pilih orang ini untuk PO yang
                        // sedang jadi status (lingkaran putih).
                        onTap: () => Navigator.of(context).pop(c),
                        title: Text(
                          c.namaOrang,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (c.nomorWA.isNotEmpty) Text(c.nomorWA),
                            if (c.alamat.isNotEmpty) Text(c.alamat),
                          ],
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete,
                              size: 20, color: Colors.red),
                          onPressed: () => ref
                              .read(customerProvider.notifier)
                              .hapus(c.id),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
