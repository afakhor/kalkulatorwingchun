// Tes fungsi terbilang (angka -> kata) di nota_pola_aman.dart.
// Jalankan: flutter test test/terbilang_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:po_kalkulator_p2p/features/nota/nota_pola_aman.dart';

void main() {
  test('angka kecil & belasan', () {
    expect(terbilang(0), 'nol');
    expect(terbilang(1), 'satu');
    expect(terbilang(10), 'sepuluh');
    expect(terbilang(11), 'sebelas');
    expect(terbilang(12), 'dua belas');
    expect(terbilang(19), 'sembilan belas');
    expect(terbilang(20), 'dua puluh');
    expect(terbilang(21), 'dua puluh satu');
    expect(terbilang(99), 'sembilan puluh sembilan');
  });

  test('ratusan & ribuan (se-)', () {
    expect(terbilang(100), 'seratus');
    expect(terbilang(101), 'seratus satu');
    expect(terbilang(110), 'seratus sepuluh');
    expect(terbilang(111), 'seratus sebelas');
    expect(terbilang(250), 'dua ratus lima puluh');
    expect(terbilang(1000), 'seribu');
    expect(terbilang(1001), 'seribu satu');
    expect(terbilang(1100), 'seribu seratus');
    expect(terbilang(11000), 'sebelas ribu');
    expect(terbilang(100000), 'seratus ribu');
    expect(terbilang(500000), 'lima ratus ribu');
  });

  test('juta, miliar, triliun', () {
    expect(terbilang(1000000), 'satu juta');
    expect(terbilang(1001000), 'satu juta seribu');
    expect(terbilang(1250000), 'satu juta dua ratus lima puluh ribu');
    expect(terbilang(2000000000), 'dua miliar');
    expect(terbilang(3000000000000), 'tiga triliun');
    expect(terbilang(999999999999999),
        'sembilan ratus sembilan puluh sembilan triliun '
        'sembilan ratus sembilan puluh sembilan miliar '
        'sembilan ratus sembilan puluh sembilan juta '
        'sembilan ratus sembilan puluh sembilan ribu '
        'sembilan ratus sembilan puluh sembilan');
  });

  test('rupiah & minus', () {
    expect(terbilangRupiah(500000), 'lima ratus ribu rupiah');
    expect(terbilang(-1500), 'minus seribu lima ratus');
  });
}
