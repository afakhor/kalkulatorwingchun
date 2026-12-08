// lib/features/po/keterangan_step.dart
// KETERANGAN STEP — mengubah rantai hitungan 1 baris PO jadi teks
// yang bisa dibaca di kolom "Keterangan" Preview Nota & PDF.
//
// Contoh baris PO: Harga 12.500, Qty 14, Step x 6
//   -> "12.500 x 14 x 6"
// Contoh dengan POT & +: Harga 20.000, Qty 3, Step POT 10, + 5.000
//   -> "20.000 x 3 POT 10% + 5.000"
//
// Teks ini DIHITUNG ULANG tiap Preview/PDF dibuka, dari isi form PO
// yang sama dengan yang dipakai menghitung Subtotal. Jadi kalau step
// diubah di kalkulator / form PO, keterangan ikut berubah sendiri
// (auto update), tidak perlu diketik manual.

/// Angka -> teks rapi: 12500 -> "12.500", 2.5 -> "2,5", 6.0 -> "6".
String angkaKeterangan(double n) {
  final negatif = n < 0;
  final a = n.abs();
  final bulat = a.truncate();
  final sisa = a - bulat;
  final s = bulat.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  var hasil = b.toString();
  if (sisa > 0.0000001) {
    // Maksimal 3 angka di belakang koma, nol di ujung dibuang.
    var desimal = sisa.toStringAsFixed(3).substring(2);
    desimal = desimal.replaceAll(RegExp(r'0+$'), '');
    if (desimal.isNotEmpty) hasil = '$hasil,$desimal';
  }
  return negatif ? '-$hasil' : hasil;
}

/// Teks keterangan dari harga, qty dan chain (list {'ops','angka'}).
/// Kosong ('') kalau harga 0 — baris kosong tidak perlu keterangan.
String teksKeteranganStep(double harga, double qty, List chain) {
  if (harga == 0) return '';
  final b = StringBuffer('${angkaKeterangan(harga)} x ${angkaKeterangan(qty)}');
  for (final pr in chain) {
    if (pr is! Map) continue;
    final ops = pr['ops']?.toString() ?? 'x';
    final angka = (pr['angka'] as num?)?.toDouble() ?? 0;
    if (ops == 'POT') {
      b.write(' POT ${angkaKeterangan(angka)}%');
    } else {
      b.write(' $ops ${angkaKeterangan(angka)}');
    }
  }
  return b.toString();
}

/// Versi untuk 1 baris map (hasil _bacaBarisPO / item arsip PO).
String keteranganDariBaris(Map m) => teksKeteranganStep(
      (m['harga'] as num?)?.toDouble() ?? 0,
      (m['qty'] as num?)?.toDouble() ?? 0,
      (m['chain'] as List?) ?? const [],
    );
