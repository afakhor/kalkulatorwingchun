import 'package:flutter/material.dart';

// FIX GENERICS: file ini pernah rusak karena editor web memakan semua
// <...> (generics) sampai hilang dari kode.
// File ini ditulis ulang lengkap dengan generics dipulihkan.
// JANGAN edit file ini lewat editor web — pakai Upload files.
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
    this.onToggleCek,
    this.judul = 'Arsip PO',
  });

  final List<Map<String, dynamic>> daftarPo;
  final ValueChanged<Map<String, dynamic>> onEdit;
  final ValueChanged<Map<String, dynamic>> onPreview;
  final ValueChanged<Map<String, dynamic>> onShare;
  final VoidCallback? onRefresh;
  final VoidCallback? onTambahPo;
  final ValueChanged<Map<String, dynamic>>? onHapus;
  final ValueChanged<Map<String, dynamic>>? onToggleCek;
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

  String _kunciKastamer(Map<String, dynamic> po) {
    final kastamer = ('${po['pelanggan'] ?? ''}').trim();
    return kastamer.isEmpty || kastamer == 'Tanpa Nama' ? 'kastamer' : kastamer;
  }

  String _kunciTanggal(Map<String, dynamic> po) {
    final tanggal = ('${po['tanggal'] ?? ''}').trim();
    return tanggal.isEmpty ? 'Tanpa Tanggal' : tanggal;
  }

  Map<String, Map<String, List<Map<String, dynamic>>>> _kelompokkan(
      List<Map<String, dynamic>> daftar) {
    final hasil = <String, Map<String, List<Map<String, dynamic>>>>{};
    for (final po in daftar) {
      final kunciK = _kunciKastamer(po);
      final kunciT = _kunciTanggal(po);
      hasil.putIfAbsent(
          kunciK, () => <String, List<Map<String, dynamic>>>{});
      hasil[kunciK]!.putIfAbsent(kunciT, () => <Map<String, dynamic>>[]);
      hasil[kunciK]![kunciT]!.add(po);
    }
    return hasil;
  }

  bool _kenaCari(Map<String, dynamic> po) {
    if (_cari.isEmpty) return true;
    final labelArsip = _kunciKastamer(po);
    final hay =
        '$labelArsip ${po['nomor'] ?? ''} ${po['tanggal'] ?? ''}'.toLowerCase();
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
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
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

  Widget _folderKastamer(
      String kastamer, Map<String, List<Map<String, dynamic>>> perTanggal) {
    final jumlahPo = perTanggal.values.fold<int>(0, (a, l) => a + l.length);
    final total = perTanggal.values
        .expand((l) => l)
        .fold<double>(
            0, (a, po) => a + ((po['total'] as num?)?.toDouble() ?? 0));
    return ExpansionTile(
      leading: const Icon(Icons.folder, color: Color(0xFF9A5B13)),
      title:
          Text(kastamer, style: const TextStyle(fontWeight: FontWeight.bold)),
      subtitle: Text(
          '${perTanggal.length} tanggal • $jumlahPo PO • ${_rupiah(total)}'),
      children: [
        for (final entriTanggal in perTanggal.entries)
          _folderTanggal(entriTanggal.key, entriTanggal.value),
      ],
    );
  }

  Widget _folderTanggal(
      String tanggal, List<Map<String, dynamic>> daftarPo) {
    final total = daftarPo.fold<double>(
        0, (a, po) => a + ((po['total'] as num?)?.toDouble() ?? 0));
    return Padding(
      padding: const EdgeInsets.only(left: 12),
      child: ExpansionTile(
        leading:
            const Icon(Icons.calendar_today, size: 20, color: Colors.teal),
        title: Text(tanggal),
        subtitle: Text('${daftarPo.length} PO • ${_rupiah(total)}'),
        children: [
          for (final po in daftarPo) _barisPo(po),
        ],
      ),
    );
  }

  Widget _barisPo(Map<String, dynamic> po) {
    final nomor = '${po['nomor'] ?? ''}';
    final rawDicek = po['dicek'];
    final dicek = rawDicek == true ||
        rawDicek == 1 ||
        rawDicek.toString() == '1' ||
        rawDicek.toString().toLowerCase() == 'true';
    final jumlahItem = (po['items'] as List?)?.length ?? 0;
    final total = ((po['total'] as num?)?.toDouble() ?? 0);
    final wa = '${po['nomorWA'] ?? ''}';

    return Padding(
      padding: const EdgeInsets.only(left: 12),
      child: ListTile(
        leading: IconButton(
          icon: Icon(
            dicek ? Icons.check_circle : Icons.radio_button_unchecked,
            color: dicek ? Colors.green : Colors.grey,
          ),
          onPressed: widget.onToggleCek != null
              ? () => widget.onToggleCek!(po)
              : null,
        ),
        title: Text(nomor.isEmpty ? '(tanpa nomor)' : nomor,
            style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(
          '$jumlahItem item • ${_rupiah(total)}'
          '${wa.isNotEmpty ? ' • WA $wa' : ''}',
        ),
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
                icon: const Icon(Icons.delete, size: 20, color: Colors.red),
                tooltip: 'Hapus PO tersimpan',
                onPressed: () => widget.onHapus!(po),
              ),
          ],
        ),
      ),
    );
  }
}
