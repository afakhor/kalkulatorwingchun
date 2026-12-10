import 'package:flutter_test/flutter_test.dart';
import 'package:po_kalkulator_p2p/features/nota/nota_thermal.dart';
import 'package:po_kalkulator_p2p/features/po/po_models.dart';

void main() {
  final po = PoOrder(
    id: 'PO-TES',
    customer: const Customer(id: 'c1', namaOrang: 'Lautan baja Sejahtera Abadi Makmur', nomorWA: ''),
    tanggal: DateTime(2026, 12, 9),
    items: const [
      PoItem(namaBarang: 'Spandek 0.25 1.1=>normal', qty: 50, hargaSatuan: 75000, satuan: '3m', keterangan: '75.000 x 50'),
      PoItem(namaBarang: 'fatho=> Toni', qty: 50, hargaSatuan: 10000, satuan: 'i'),
    ],
  );

  for (final k in ukuranThermal) {
    test('struk ${k.nama} tidak ada baris yang lewat ${k.kolom} kolom', () {
      final b = barisStruk(po, kolom: k.kolom, nomor: 'B.W - 000003B.I-SEQA-791C');
      for (final s in b) {
        expect(s.length, lessThanOrEqualTo(k.kolom), reason: '"$s"');
      }
      expect(b.any((s) => s.contains('TOTAL') && s.contains('4.250.000')), isTrue);
    });
  }

  test('kiriKanan rata kanan pas lebar', () {
    expect(kiriKanan('Sub Total', '500.000', 32).length, 32);
  });

  test('blokir: rincian barang tidak dicetak', () {
    final b = barisStruk(po, kolom: 32, nomor: 'X', blokir: true);
    expect(b.any((s) => s.contains('Spandek')), isFalse);
    expect(b.any((s) => s.contains('DILINDUNGI')), isTrue);
  });

  test('penutup: nama toko tidak terbelah di semua ukuran kertas', () {
    for (final k in ukuranThermal) {
      final b = barisStruk(po, kolom: k.kolom, nomor: 'X');
      expect(b.where((s) => s.contains('BASKORO WINGCHUN,')).length, 1, reason: k.nama);
    }
  });
}
