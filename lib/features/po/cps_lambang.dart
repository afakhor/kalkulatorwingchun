// CPS LAMBANG: parser baris CPS berpenanda simbol.
//
//   # nama   @ varian   / satuan   = harga   " / x qty
//   ! kode   ~ kategori   % POT
//
// Satu field diawali simbolnya dan diakhiri tepat sebelum simbol
// berikutnya (atau akhir baris). Field tidak harus urut dan tidak
// harus lengkap: yang tidak ditulis memakai nilai kosong/0, qty
// yang tidak ditulis dianggap 1. Simbol penanda harus di awal baris
// atau didahului spasi, supaya simbol yang menempel di tengah nama
// tidak memotong field. Contoh:
//   #0.30 span /4m a "50
//   "50 /4m a #0.30 span          (hasilnya sama)
//   !KNL-C7570 #Kanal C7570 ~Besi @Putih /ikat =121660 x10 %10
//
// Baris tanpa simbol penanda mengembalikan null, supaya format CPS
// lama (Nama QTY SATUAN HARGA) tetap diurai parser lama.

class BarisCpsLambang {
  BarisCpsLambang({
    this.nama = '',
    this.varian = '',
    this.satuan = '',
    this.harga = 0,
    this.qty = 1,
    this.kode = '',
    this.kategori = '',
    this.pot = 0,
  });

  String nama;
  String varian;
  String satuan;
  double harga;
  double qty;
  String kode;
  String kategori;
  double pot;

  Map<String, dynamic> toMap() {
    return {
      'nama': nama.isEmpty ? 'Barang' : nama,
      'varian': varian,
      'satuan': satuan,
      'harga': harga,
      'qty': qty,
      'kode': kode,
      'kategori': kategori,
      'pot': pot,
      'dariCps': true,
    };
  }
}

/// Angka Indonesia: titik ribuan dibuang, koma jadi titik desimal,
/// 'Rp' dan spasi ditoleransi. Contoh: '121.660' -> 121660,
/// '2,5' -> 2.5.
double _angkaLambang(String s) {
  var t = s.trim().replaceAll(RegExp(r'[Rr][Pp]'), '').replaceAll(' ', '');
  if (t.isEmpty) return 0;
  if (t.contains(',')) {
    t = t.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(t)) {
    t = t.replaceAll('.', '');
  }
  return double.tryParse(t) ?? 0;
}

const _simbolTeks = {'#', '@', '/', '!', '~'};
const _simbolAngka = {'=', '"', 'x', 'X', '%', '“', '”'};

/// Urai satu baris CPS Lambang. Null bila baris tidak memakai simbol
/// penanda (selain x qty sendirian), artinya baris format lama.
BarisCpsLambang? parseCpsLambang(String mentah) {
  final line = mentah.trim();
  if (line.isEmpty) return null;

  final hits = <({String simbol, int index})>[];
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    final teks = _simbolTeks.contains(c);
    final angka = _simbolAngka.contains(c);
    if (!teks && !angka) continue;
    if (i > 0 && line[i - 1] != ' ' && line[i - 1] != '\t') continue;
    final rest = line.substring(i + 1).trimLeft();
    if (rest.isEmpty) continue;
    if (angka && !RegExp(r'^[0-9]').hasMatch(rest)) continue;
    if (teks && !RegExp(r'^[A-Za-z0-9]').hasMatch(rest)) continue;
    hits.add((simbol: c, index: i));
  }

  // x sendirian bukan penanda Lambang, supaya baris format lama yang
  // mengandung x tetap diurai parser lama.
  final adaPenanda = hits.any((h) => h.simbol != 'x' && h.simbol != 'X');
  if (!adaPenanda) return null;

  final baris = BarisCpsLambang();
  for (var j = 0; j < hits.length; j++) {
    final start = hits[j].index + 1;
    final end = j + 1 < hits.length ? hits[j + 1].index : line.length;
    final nilai = line.substring(start, end).trim();
    switch (hits[j].simbol) {
      case '#':
        baris.nama = nilai;
        break;
      case '@':
        baris.varian = nilai;
        break;
      case '/':
        baris.satuan = nilai;
        break;
      case '=':
        baris.harga = _angkaLambang(nilai);
        break;
      case '"':
      case '“':
      case '”':
      case 'x':
      case 'X':
        baris.qty = _angkaLambang(nilai);
        break;
      case '!':
        baris.kode = nilai;
        break;
      case '~':
        baris.kategori = nilai;
        break;
      case '%':
        baris.pot = _angkaLambang(nilai);
        break;
    }
  }
  return baris;
}
