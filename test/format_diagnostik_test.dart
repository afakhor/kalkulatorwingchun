import 'package:flutter_test/flutter_test.dart';
// ignore: avoid_relative_lib_imports
import '../lib/core/formatter.dart';

// TEST DIAGNOSTIK SEMENTARA - bukan test beneran.
// Tujuannya: menampilkan nilai ASLI formatRupiah di log CI,
// supaya ketahuan persis nilai mana yang beda dengan expect() di test asli.
// Setelah ketahuan, hapus file ini.
// Import pakai relatif (../lib/...) + ignore di atasnya, supaya tidak
// tergantung nama package di pubspec.yaml dan tidak kena info
// avoid_relative_lib_imports (CI ini gagal walau hanya info).
void main() {
  test('DIAGNOSTIK formatRupiah - tampilkan nilai asli', () {
    final kasus = <num>[0, 500, 999, 1000, 1500, 20000, 50000, 83333, 100000, 1000000, 1234567, 1234567.89, -25000, -1000, -1000000, 1000.5, 999.9];
    for (final v in kasus) {
      // ignore: avoid_print
      print('DIAGNOSTIK formatRupiah($v) = [${formatRupiah(v)}]');
    }
    expect(true, isTrue);
  });
}
