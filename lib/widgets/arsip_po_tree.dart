import 'package:flutter/material.dart';

/// HOMESCREEN ARSIP PO — tree: Kastamer -> Waktu PO -> Nomor PO.
///
/// Mirip kartu daftar di screenshot (lingkaran hijau): 1 kartu, header +
/// daftar yang bisa dilipat per kastamer, per tanggal, lalu tiap PO punya
/// 3 ikon: edit, preview nota, share PDF ke WA.
///
/// Widget ini sengaja TIDAK ambil data sendiri dari database, supaya tidak
/// bergantung ke path import / nama fungsi di file lain. Parent yang sudah
/// punya datanya yang mengisi [daftarPo] — di proyek ini dari
/// `PoDatabase().muatSemuaPo()`, yang tiap PO-nya berisi:
///   id, nomor, tanggal, pelanggan, total (double), nomorWA, dicek, items.
///
/// Cara pakai dari HomeDaftarPO:
/// ```dart
/// ArsipPoTree(
///   daftarPo: _daftarPoTersimpan, // hasil PoDatabase().muatSemuaPo()
///   onEdit: (po) => _bukaPoDariArsip(po), // fungsi yang dipakai tombol PO sekarang:
///   //   buka kalkulator langsung menampilkan PO yang termaktub
///   onPreview: (po) => _bukaPreviewNota(po), // tampilkan NotaPreview PO itu
///   onShare: (po) => shareNotaPdf(po), // share PDF ke WA, fungsi yang sudah ada
///   onRefresh: () => _muatUlangArsip(),
/// )
/// ```
class ArsipPoTree extends StatefulWidget {
  const ArsipPoTree({
    super.key,
    required this.daftarPo,
    required this.onEdit,
    required this.onPreview,
    required this.onShare,
    this.onRefresh,
    this.onTambahPo,
    this.onHapus,
    this.judul = 'Arsip PO',
  });

  /// Daftar PO tersimpan, urutan apa adanya dari database (terbaru dulu).
  final List<Map<String, dynamic>> daftarPo;

  /// Ikon edit: buka kalkulator langsung menampilkan PO yang termaktub.
  final ValueChanged<Map<String, dynamic>> onEdit;

  /// Ikon preview: preview nota PO yang ditap.
  final ValueChanged<Map<String, dynamic>> onPreview;

  /// Ikon share: share PDF PO itu ke WA.
  final ValueChanged<Map<String, dynamic>> onShare;

  /// Tombol refresh di header. Boleh null kalau parent refresh dari luar.
  final VoidCallback? onRefresh;

  /// Tombol + di header (buat PO baru). Boleh null kalau tidak dipakai.
  final VoidCallback? onTambahPo;

  /// Ikon hapus: hapus PO tersimpan (dari database + daftar).
  /// Boleh null kalau hapus tidak dipakai.
  final ValueChanged<Map<String, dynamic>>? onHapus;

  /// Judul kartu. Default 'Arsip PO'.
  final String judul;

  @override
  State<ArsipPoTree> createState() => _ArsipPoTreeState();
}

class _ArsipPoTreeState extends State<ArsipPoTree> {
  final _cariCtrl = TextEditingController();
  String _cari = '';

  @override
  void dispose() {
    _cariCtrl.dispose();
    super.dispose();
  }

  // Rupiah pakai titik, seperti tempat lain di luar layar kalkulator.
  // Tidak pakai import formatter supaya widget ini berdiri sendiri.
  String _rupiah(num v) {
    final negatif = v < 0;
    var s = v.abs().round().toString();
    final buf = StringBuffer();
    while (s.length > 3) {
      buf.write('.${s.substring(s.length - 3)}');
      s = s.substring(0, s.length - 3);
    }
    buf.write(s);
    final depan = buf.toString().split('.').reversed.join('.');
    return '${negatif ? '-' : ''}Rp $depan';
  }

  // Kelompokkan: kastamer -> tanggal -> daftar PO.
  // Pakai LinkedHashMap implisit dari Map literal: urutan insert terjaga,
  // jadi urutan dari database (terbaru dulu) tidak berubah.
  Map<String, Map<String, List<Map<String, dynamic>>>> _kelompokkan(
      List<Map<String, dynamic>> daftar) {
    final hasil = <String, Map<String, List<Map<String, dynamic>>>>{};
    for (final po in daftar) {
      final kastamer = ('${po['pelanggan'] ?? ''}').trim();
      // Arsip: tanpa nama -> grup 'kastamer'. Data PO-nya tetap 'Tanpa Nama',
      // jadi yang tampil di form PO / nota / PDF tidak berubah.
      final kunciKastamer =
          kastamer.isEmpty || kastamer == 'Tanpa Nama' ? 'kastamer' : kastamer;
      final tanggal = ('${po['tanggal'] ?? ''}').trim();
      final kunciTanggal = tanggal.isEmpty ? 'Tanpa Tanggal' : tanggal;
      hasil.putIfAbsent(kunciKastamer, () => <String, List<Map<String, dynamic>>>{});
      hasil[kunciKastamer]!
          .putIfAbsent(kunciTanggal, () => <Map<String, dynamic>>[]);
      hasil[kunciKastamer]![kunciTanggal]!.add(po);
    }
    return hasil;
  }

  bool _kenaCari(Map<String, dynamic> po) {
    if (_cari.isEmpty) return true;
    // Cari 'kastamer' juga harus ketemu PO tanpa nama.
    final labelArsip = ('${po['pelanggan'] ?? ''}').trim().isEmpty ||
            ('${po['pelanggan'] ?? ''}').trim() == 'Tanpa Nama'
        ? 'kastamer'
        : '${po['pelanggan'] ?? ''}';
    final hay = '$labelArsip ${po['nomor'] ?? ''} '
            '${po['tanggal'] ?? ''}'
        .toLowerCase();
    return hay.contains(_cari);
  }

  @override
  Widget build(BuildContext context) {
    final tersaring = widget.daftarPo.where(_kenaCari).toList();
    final tree = _kelompokkan(tersaring);
    final totalSemua = tersaring.fold<double>(
        0, (a, po) => a + ((po['total'] as num?)?.toDouble() ?? 0));

    return Card(
      margin: const EdgeInsets.all(12),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // ===== HEADER: judul + refresh + tambah (mirip screenshot) =====
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.judul,
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                ),
                if (widget.onRefresh != null)
                  IconButton(
                    icon: const Icon(Icons.refresh),
                    tooltip: 'Muat ulang arsip',
                    onPressed: widget.onRefresh,
                  ),
                if (widget.onTambahPo != null)
                  InkWell(
                    onTap: widget.onTambahPo,
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF9A5B13),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Icon(Icons.add,
                          color: Colors.white, size: 20),
                    ),
                  ),
              ],
            ),
          ),
          // ===== CARI =====
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: TextField(
              controller: _cariCtrl,
              decoration: const InputDecoration(
                hintText: 'Cari kastamer / nomor PO / tanggal...',
                prefixIcon: Icon(Icons.search, size: 20),
                isDense: true,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(12))),
              ),
              onChanged: (v) => setState(() => _cari = v.trim().toLowerCase()),
            ),
          ),
          // ===== RINGKASAN =====
          Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                Text('${tersaring.length} PO',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(width: 12),
                Text('Total ${_rupiah(totalSemua)}',
                    style: TextStyle(color: Colors.grey.shade700)),
              ],
            ),
          ),
          const Divider(height: 1),
          // ===== TREE =====
          if (tersaring.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Belum ada PO tersimpan.',
                  style: TextStyle(color: Colors.grey)),
            )
          else
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final entriKastamer in tree.entries)
                    _folderKastamer(entriKastamer.key, entriKastamer.value),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // LEVEL 1: 📁 kastamer
  Widget _folderKastamer(
      String kastamer, Map<String, List<Map<String, dynamic>>> perTanggal) {
    final jumlahPo =
        perTanggal.values.fold<int>(0, (a, l) => a + l.length);
    final total = perTanggal.values
        .expand((l) => l)
        .fold<double>(0, (a, po) => a + ((po['total'] as num?)?.toDouble() ?? 0));
    return ExpansionTile(
      leading: const Icon(Icons.folder, color: Color(0xFF9A5B13)),
      title: Text(kastamer,
          style: const TextStyle(fontWeight: FontWeight.bold)),
      subtitle: Text('$jumlahPo PO • ${_rupiah(total)}'),
      children: [
        for (final entriTanggal in perTanggal.entries)
          _folderTanggal(entriTanggal.key, entriTanggal.value),
      ],
    );
  }

  // LEVEL 2: 📁 waktu PO (tanggal)
  Widget _folderTanggal(String tanggal, List<Map<String, dynamic>> daftarPo) {
    final total = daftarPo.fold<double>(
        0, (a, po) => a + ((po['total'] as num?)?.toDouble() ?? 0));
    return Padding(
      padding: const EdgeInsets.only(left: 12),
      child: ExpansionTile(
        leading: const Icon(Icons.calendar_today,
            size: 20, color: Colors.teal),
        title: Text(tanggal),
        subtitle: Text('${daftarPo.length} PO • ${_rupiah(total)}'),
        children: [
          for (final po in daftarPo) _barisPo(po),
        ],
      ),
    );
  }

  // LEVEL 3: daun — 1 PO + 3 ikon (edit / preview / share)
  Widget _barisPo(Map<String, dynamic> po) {
    final nomor = '${po['nomor'] ?? ''}';
    final dicek = ((po['dicek'] as num?)?.toInt() ?? 0) != 0;
    final jumlahItem = (po['items'] as List?)?.length ?? 0;
    final total = ((po['total'] as num?)?.toDouble() ?? 0);
    final wa = '${po['nomorWA'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.only(left: 12),
      child: ListTile(
        leading: Icon(
          dicek ? Icons.check_circle : Icons.radio_button_unchecked,
          color: dicek ? Colors.green : Colors.grey,
        ),
        title: Text(nomor.isEmpty ? '(tanpa nomor)' : nomor,
            style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(
          '$jumlahItem item • ${_rupiah(total)}'
          '${wa.isNotEmpty ? ' • WA $wa' : ''}',
        ),
        // Tap baris = edit, sama seperti tap tombol PO.
        onTap: () => widget.onEdit(po),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.edit, size: 20),
              tooltip: 'Edit: buka di kalkulator',
              onPressed: () => widget.onEdit(po),
            ),
            IconButton(
              icon: const Icon(Icons.visibility, size: 20),
              tooltip: 'Preview nota',
              onPressed: () => widget.onPreview(po),
            ),
            IconButton(
              icon: const Icon(Icons.share, size: 20),
              tooltip: 'Share PDF ke WA',
              onPressed: () => widget.onShare(po),
            ),
            if (widget.onHapus != null)
              IconButton(
                icon: const Icon(Icons.delete,
                    size: 20, color: Colors.red),
                tooltip: 'Hapus PO tersimpan',
                onPressed: () => widget.onHapus!(po),
              ),
          ],
        ),
      ),
    );
  }
}
