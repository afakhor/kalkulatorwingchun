// LS KILAT: parser draft teks tambah barang.
//
// Format draft (tekan lama tombol + di panel LS):
//   Kanal C7570
//   @Putih 12166 btg
//   +ikat x10 btg
//   +dus x50 btg = 580000
//   @Hitam 12.500 btg
//   +ikat x10 btg
//
// Baris pertama = nama barang. Baris '@' = varian + harga varian/acuan +
// satuan dasar. Baris '+' = satuan tambahan milik varian di atasnya:
// nama satuan, ops x/÷, isi, unit tujuan, dan nominal manual opsional
// sesudah '='. Tanpa nominal manual, nominal dihitung rumus lama
// (hitungNominal di home_daftar_po.dart) — parser ini hanya mengurai teks
// ke struktur yang sama dengan field form Tambah Barang, bukan jalur
// simpan kedua.

class DraftSatuanKilat {
  DraftSatuanKilat({
    required this.nama,
    required this.op,
    required this.isi,
    required this.unit,
    this.nominalManual,
  });

  String nama;
  String op; // 'x' atau '÷'
  double isi;
  String unit;
  double? nominalManual;
}

class DraftVarianKilat {
  DraftVarianKilat({
    required this.nama,
    required this.harga,
    required this.satuanDasar,
    List<DraftSatuanKilat>? satuan,
  }) : satuan = satuan ?? [];

  String nama;
  double harga;
  String satuanDasar;
  final List<DraftSatuanKilat> satuan;
}

class DraftKilat {
  DraftKilat({required this.nama, List<DraftVarianKilat>? varian})
    : varian = varian ?? [];

  String nama;
  final List<DraftVarianKilat> varian;
}

/// Angka Indonesia: titik ribuan dibuang, koma jadi titik desimal,
/// 'Rp' dan spasi ditoleransi. Contoh: '12.166' -> 12166, '2,5' -> 2.5.
double? _angkaKilat(String s) {
  var t = s.trim().replaceAll(RegExp(r'[Rr][Pp]'), '').replaceAll(' ', '');
  if (t.isEmpty) return null;
  if (t.contains(',')) {
    t = t.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(t)) {
    t = t.replaceAll('.', '');
  }
  return double.tryParse(t);
}

bool _tokenAngka(String s) =>
    RegExp(r'^(rp)?[\d][\d.,]*$', caseSensitive: false).hasMatch(s);

DraftKilat parseDraftKilat(String teks) {
  final baris = teks
      .split('\n')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  final draft = DraftKilat(nama: '');
  DraftVarianKilat? varianAktif;
  for (final line in baris) {
    if (line.startsWith('@')) {
      final token = line.substring(1).trim().split(RegExp(r'\s+'));
      final idxHarga = token.indexWhere(_tokenAngka);
      String nama;
      double harga;
      String dasar;
      if (idxHarga < 0) {
        nama = token.join(' ');
        harga = 0;
        dasar = 'pcs';
      } else {
        nama = token.sublist(0, idxHarga).join(' ');
        harga = _angkaKilat(token[idxHarga]) ?? 0;
        dasar = idxHarga + 1 < token.length ? token[idxHarga + 1] : 'pcs';
      }
      varianAktif = DraftVarianKilat(
        nama: nama,
        harga: harga,
        satuanDasar: dasar.isEmpty ? 'pcs' : dasar,
      );
      draft.varian.add(varianAktif);
    } else if (line.startsWith('+')) {
      if (varianAktif == null) {
        varianAktif = DraftVarianKilat(nama: '', harga: 0, satuanDasar: 'pcs');
        draft.varian.add(varianAktif);
      }
      final m = RegExp(
        r'^(.+?)\s*([xX×÷/])\s*([\d][\d.,]*)\s*(\S+)?\s*(?:=\s*(.+))?$',
      ).firstMatch(line.substring(1).trim());
      if (m == null) continue;
      final opMentah = m.group(2)!;
      varianAktif.satuan.add(
        DraftSatuanKilat(
          nama: m.group(1)!.trim(),
          op: (opMentah == '÷' || opMentah == '/') ? '÷' : 'x',
          isi: _angkaKilat(m.group(3)!) ?? 1,
          unit: (m.group(4) ?? varianAktif.satuanDasar).trim(),
          nominalManual: m.group(5) == null ? null : _angkaKilat(m.group(5)!),
        ),
      );
    } else if (draft.nama.isEmpty && draft.varian.isEmpty) {
      draft.nama = line;
    }
  }
  return draft;
}

String _angkaTeks(double v) =>
    v == v.roundToDouble() ? '${v.round()}' : '$v'.replaceAll('.', ',');

/// Tulis balik draft ke teks (sesudah edit lewat input field di atas baris).
String draftKilatKeTeks(DraftKilat draft) {
  final baris = <String>[draft.nama];
  for (final v in draft.varian) {
    baris.add('@${v.nama} ${_angkaTeks(v.harga)} ${v.satuanDasar}');
    for (final s in v.satuan) {
      final manual = s.nominalManual == null
          ? ''
          : ' = ${_angkaTeks(s.nominalManual!)}';
      baris.add('+${s.nama} ${s.op}${_angkaTeks(s.isi)} ${s.unit}$manual');
    }
  }
  return baris.join('\n');
}
