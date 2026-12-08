// nota_pola_aman.dart — PENGAMAN VISUAL FAKTUR (gaya uang kertas)
//
// File ini cuma "dapur" bahan: hitung pola, susun teks. TIDAK menggambar.
// Yang menggambar ada 2:
//   - nota_pdf.dart     -> pakai package:pdf (pw.*)
//   - nota_preview.dart -> pakai Flutter (CustomPainter)
// Karena dua-duanya ambil bahan dari sini, pola di PDF dan Preview SAMA.
//
// 4 lapis pengaman:
//  1. Guilloche  : garis lengkung halus berulang di belakang faktur.
//                  Kalau AI mengganti angka, pola di bawah angka itu
//                  harus ditebak ulang -> biasanya jadi buram/putus.
//  2. Microtext  : garis pemisah yang sebenarnya tulisan super kecil
//                  (nama toko, BABE INFO, nomor, total, nama pelanggan).
//                  Di-zoom kelihatan; AI biasanya membuatnya jadi ngaco.
//  3. Terbilang  : total ditulis juga dalam huruf. AI yang cuma ganti
//                  angka akan membuat angka != huruf.
//  4. Watermark  : tulisan miring sangat tipis (±4%) menutupi SELURUH
//                  faktur termasuk di atas angka. Mata hampir tidak lihat,
//                  tapi pikselnya ada, jadi ikut "rusak" kalau diedit.
//
// Jujur: ini membuat editan AI GAMPANG KETAHUAN, bukan mustahil.

import 'dart:math';

/// Satu titik (x, y). Dibuat sendiri supaya file ini tidak butuh
/// Flutter maupun package:pdf — bisa dipakai dua-duanya.
class Titik {
  final double x;
  final double y;
  const Titik(this.x, this.y);
}

// ---------------------------------------------------------------------------
// 0. BIBIT (seed) — angka tetap dari nomor faktur.
// ---------------------------------------------------------------------------

/// Ubah teks (nomor faktur) jadi angka tetap. Nomor sama -> angka sama,
/// jadi tiap faktur punya pola sendiri tapi selalu bisa digambar ulang.
/// (Pakai rumus FNV sederhana, bukan String.hashCode yang bisa beda
/// antar perangkat.)
int bibitDari(String teks) {
  var h = 0x811C9DC5;
  for (final c in teks.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h;
}

// ---------------------------------------------------------------------------
// 1. GUILLOCHE — kumpulan garis lengkung.
// ---------------------------------------------------------------------------

/// Hasil: daftar garis. Tiap garis = daftar titik yang disambung.
/// [lebar] & [tinggi] = ukuran area yang mau dihias.
List<List<Titik>> polaGuilloche(int bibit, double lebar, double tinggi) {
  final acak = Random(bibit);
  final garis = <List<Titik>>[];
  garis.addAll(_pitaGelombang(acak, lebar, tinggi));
  garis.addAll(_roset(acak, lebar, tinggi));
  return garis;
}

/// Pita gelombang: banyak garis sinus bertumpuk, geser sedikit-sedikit.
/// Mirip garis-garis halus di pinggir uang kertas.
List<List<Titik>> _pitaGelombang(Random acak, double lebar, double tinggi) {
  final hasil = <List<Titik>>[];
  final jumlahPita = 4 + acak.nextInt(2); // 4-5 pita sepanjang faktur
  for (var p = 0; p < jumlahPita; p++) {
    final tengahY = tinggi * (p + 0.5) / jumlahPita;
    final tinggiGel = 5.0 + acak.nextDouble() * 5; // besar gelombang
    final f1 = 2 * pi / (40 + acak.nextDouble() * 50); // gelombang besar
    final f2 = 2 * pi / (9 + acak.nextDouble() * 9); // riak kecil
    for (var i = 0; i < 8; i++) {
      final fase = i * 0.4;
      final geser = (i - 4) * 1.8;
      final titik = <Titik>[];
      for (double x = 0; x <= lebar; x += 2) {
        final y =
            tengahY +
            geser +
            tinggiGel * sin(f1 * x + fase) +
            2.2 * sin(f2 * x - fase * 2);
        titik.add(Titik(x, y));
      }
      hasil.add(titik);
    }
  }
  return hasil;
}

/// Roset: bunga dari garis melingkar (seperti stempel di uang kertas).
List<List<Titik>> _roset(Random acak, double lebar, double tinggi) {
  final hasil = <List<Titik>>[];
  final cx = lebar * (0.55 + acak.nextDouble() * 0.2);
  final cy = tinggi * (0.45 + acak.nextDouble() * 0.15);
  final jari = min(lebar, tinggi) * 0.22;
  final kelopak = 9 + acak.nextInt(6); // jumlah kelopak
  for (var lapis = 0; lapis < 14; lapis++) {
    final r = jari * (0.5 + lapis * 0.035);
    // Lapis ganjil diputar setengah kelopak -> garis saling mengunci.
    final putar = (lapis.isOdd ? pi / kelopak : 0) + lapis * 0.04;
    final titik = <Titik>[];
    for (double t = 0; t <= 2 * pi + 0.01; t += 0.02) {
      final rr = r + jari * 0.09 * sin(kelopak * t + putar);
      titik.add(Titik(cx + rr * cos(t), cy + rr * sin(t)));
    }
    hasil.add(titik);
  }
  return hasil;
}

// ---------------------------------------------------------------------------
// 2. MICROTEXT & 4. WATERMARK — susun teks berulang.
// ---------------------------------------------------------------------------

/// Teks satu putaran microtext. Contoh:
/// BASKORO WINGCHUN•BABE INFO•B.W - 000001-M9EP-8030•1250000•BUDI•
String teksMicro({
  required String namaToko,
  required String nomor,
  required int total,
  required String pelanggan,
  String pemisah = '•',
}) =>
    '${namaToko.toUpperCase()}${pemisah}BABE INFO$pemisah$nomor$pemisah'
    '$total$pemisah${pelanggan.toUpperCase()}$pemisah';

/// Ulang [teks] sampai minimal [panjang] huruf (untuk mengisi 1 garis).
String ulangi(String teks, int panjang) {
  if (teks.isEmpty) return '';
  final b = StringBuffer();
  while (b.length < panjang) {
    b.write(teks);
  }
  return b.toString();
}

/// Teks satu baris watermark tipis. Contoh:
/// BASKORO WINGCHUN • BABE INFO • B.W - 000001-M9EP-8030 • Rp 1.250.000
String teksWatermark({
  required String namaToko,
  required String nomor,
  required String totalRp,
  String pemisah = '•',
}) =>
    '${namaToko.toUpperCase()} $pemisah BABE INFO $pemisah $nomor $pemisah $totalRp $pemisah ';

/// LAPIS 5: PITA CEK — satu baris yang MASIH KEBACA MATA (bukan microtext).
/// Isinya KOP + BABE INFO + nomor + jumlah barang + total + pelanggan.
/// Dicetak 2x (di bawah kop & di atas tanda tangan). Orang yang edit nota
/// harus mengganti semua ini dengan cocok di 2 tempat; kalau satu saja lupa
/// atau beda dengan kop/total/nama di atasnya, ketahuan TANPA zoom.
/// Contoh:
/// ASLI • BASKORO WINGCHUN • BABE INFO • 000001B.I-S9BQ-F37F • 2 BARANG • TOTAL Rp 6.250.000 • LAUTAN BAJA
String teksPitaCek({
  required String namaToko,
  required String nomor,
  required String totalRp,
  required String pelanggan,
  required int jumlahBarang,
  String pemisah = '•',
}) =>
    'ASLI $pemisah ${namaToko.toUpperCase()} $pemisah BABE INFO $pemisah '
    '$nomor $pemisah $jumlahBarang BARANG $pemisah TOTAL $totalRp $pemisah '
    '${pelanggan.toUpperCase()}';

/// LAPIS 6: GARIS POTONG — garis gelombang PUTIH super tipis yang
/// "mengiris" huruf besar (KOP, BABE INFO, FAKTUR, nama, total).
/// Mata normal tetap bisa baca (garisnya tipis), tapi tiap huruf jadi
/// terpotong-potong dengan pola unik per faktur (di-seed dari nomor).
/// AI yang mengganti tulisan harus menggambar ulang irisan ini persis;
/// biasanya gagal -> huruf hasil edit jadi belang / patah / tidak rata.
/// [jarak] = jarak antar garis (ikut ukuran huruf, kira-kira size / 3.5).
List<List<Titik>> garisPotong(int bibit, double lebar, double tinggi, double jarak) {
  final acak = Random(bibit);
  final hasil = <List<Titik>>[];
  for (var y = jarak * 0.6; y < tinggi; y += jarak) {
    final fase = acak.nextDouble() * pi * 2;
    final amp = jarak * (0.18 + acak.nextDouble() * 0.12);
    final panjangGelombang = 6 + acak.nextDouble() * 6;
    final garis = <Titik>[];
    for (var x = 0.0; x <= lebar; x += 1.5) {
      garis.add(Titik(x, y + sin(x / panjangGelombang + fase) * amp));
    }
    hasil.add(garis);
  }
  return hasil;
}

// ---------------------------------------------------------------------------
// 3. TERBILANG — angka jadi kata. 1250000 -> "satu juta dua ratus lima
//    puluh ribu rupiah".
// ---------------------------------------------------------------------------

const _satuan = [
  '',
  'satu',
  'dua',
  'tiga',
  'empat',
  'lima',
  'enam',
  'tujuh',
  'delapan',
  'sembilan',
  'sepuluh',
  'sebelas',
];

/// Angka 0..999 jadi kata ("" untuk 0).
String _ratusan(int n) {
  if (n < 12) return _satuan[n];
  if (n < 20) return '${_satuan[n - 10]} belas';
  if (n < 100) {
    final sisa = n % 10;
    return '${_satuan[n ~/ 10]} puluh${sisa > 0 ? ' ${_satuan[sisa]}' : ''}';
  }
  final depan = n ~/ 100 == 1 ? 'seratus' : '${_satuan[n ~/ 100]} ratus';
  final sisa = n % 100;
  return sisa > 0 ? '$depan ${_ratusan(sisa)}' : depan;
}

/// Angka jadi kata bahasa Indonesia (tanpa "rupiah"). Sampai ratusan triliun.
/// 0 -> "nol", 1000 -> "seribu", 1001000 -> "satu juta seribu".
String terbilang(int angka) {
  if (angka == 0) return 'nol';
  if (angka < 0) return 'minus ${terbilang(-angka)}';
  // Lebih dari 999 triliun: tidak masuk akal untuk faktur, tulis angkanya saja.
  if (angka >= 1000000000000000) return '$angka';
  const tingkat = ['', 'ribu', 'juta', 'miliar', 'triliun'];
  final bagian = <String>[];
  var sisa = angka;
  var i = 0;
  while (sisa > 0) {
    final tiga = sisa % 1000; // ambil 3 angka paling belakang
    if (tiga > 0) {
      if (i == 1 && tiga == 1) {
        bagian.insert(0, 'seribu'); // bukan "satu ribu"
      } else {
        final kata = _ratusan(tiga);
        bagian.insert(0, tingkat[i].isEmpty ? kata : '$kata ${tingkat[i]}');
      }
    }
    sisa ~/= 1000;
    i++;
  }
  return bagian.join(' ');
}

/// Versi untuk faktur: "satu juta dua ratus lima puluh ribu rupiah".
String terbilangRupiah(int angka) => '${terbilang(angka)} rupiah';
