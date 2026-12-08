import 'package:flutter_test/flutter_test.dart';
import 'package:po_kalkulator_p2p/features/po/keterangan_step.dart';

void main() {
  test('angka rapi', () {
    expect(angkaKeterangan(12500), '12.500');
    expect(angkaKeterangan(6.0), '6');
    expect(angkaKeterangan(2.5), '2,5');
    expect(angkaKeterangan(1250000), '1.250.000');
  });
  test('keterangan dari step', () {
    expect(teksKeteranganStep(12500, 14, [{'ops': 'x', 'angka': 6.0}]), '12.500 x 14 x 6');
    expect(teksKeteranganStep(20000, 3, [{'ops': 'POT', 'angka': 10}, {'ops': '+', 'angka': 5000}]),
        '20.000 x 3 POT 10% + 5.000');
    expect(teksKeteranganStep(75000, 50, const []), '75.000 x 50');
    expect(teksKeteranganStep(0, 0, const []), '');
  });
  test('dari map baris', () {
    expect(keteranganDariBaris({'harga': 12500.0, 'qty': 14.0, 'chain': [{'ops': '÷', 'angka': 2}]}), '12.500 x 14 ÷ 2');
  });
}
