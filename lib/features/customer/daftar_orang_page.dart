// FILE: lib/features/customer/daftar_orang_page.dart
//
// HANYA DaftarOrangPage + SaranPelangganList. TIDAK ada CustomerNotifier /
// customerProvider di file ini — itu di customer_provider.dart.
// File ini SEBELUMNYA berisi stub kedua:
//   class DaftarOrangPage extends StatelessWidget ... Text('Daftar Orang -
//   cari by namaOrang, bukan ID')
// Stub itu yang tampil di screenshot. Stub SUDAH DIHAPUS. File ini
// sekarang hanya punya SATU class DaftarOrangPage (yang lengkap).
// Tap list = pop(Customer) -> form PO isi nama + WA + alamat sekaligus.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../po/po_models.dart';
import 'customer_provider.dart';

// class DaftarOrangPage (yang ini).
// JANGAN tambah lagi class DaftarOrangPage kedua (stub) di bawah —
// itu yang bikin compile gagal & APK lama (stub) yang terus jalan.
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

// ==========================================================================
// SaranPelangganList — dropdown saran untuk form PO (lingkaran hijau).
// Dipasang DI BAWAH kolom Nama Pelanggan di home_daftar_po:
//
//   SaranPelangganList(
//     keyword: _namaC.text,
//     onPilih: (c) {
//       // isi ketiga kolom sekaligus, tanpa memicu loop listener:
//       _sedangSinkron = true;
//       _namaC.text = c.namaOrang;
//       _waC.text = c.nomorWA;
//       _alamatC.text = c.alamat;
//       _sedangSinkron = false;
//       _sembunyikanSaran();
//       _sinkronPelangganDari(nama: c.namaOrang, wa: c.nomorWA,
//           alamat: c.alamat);
//     },
//   )
//
// Kalau keyword kosong / tidak ada yang cocok -> tampil SizedBox
// (tidak makan tempat). Satu-satunya jalan saran masuk ke form PO:
// lewat onPilih ini — tidak ada logika PO yang diubah dari sini.
// ==========================================================================
class SaranPelangganList extends ConsumerWidget {
  const SaranPelangganList({
    super.key,
    required this.keyword,
    required this.onPilih,
  });

  final String keyword;
  final void Function(Customer c) onPilih;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saran =
        ref.watch(customerProvider.notifier).saranPelanggan(keyword);
    if (saran.isEmpty) return const SizedBox.shrink();
    return Material(
      elevation: 4,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 220),
        child: ListView.builder(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          itemCount: saran.length,
          itemBuilder: (_, i) {
            final c = saran[i];
            return ListTile(
              dense: true,
              title: Text(
                c.namaOrang,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                c.nomorWA.isNotEmpty ? c.nomorWA : 'tanpa WA',
                style: TextStyle(
                  color: c.nomorWA.isNotEmpty ? Colors.black54 : Colors.red,
                ),
              ),
              trailing: c.alamat.isNotEmpty
                  ? const Icon(Icons.location_on, size: 16)
                  : null,
              onTap: () => onPilih(c),
            );
          },
        ),
      ),
    );
  }
}
