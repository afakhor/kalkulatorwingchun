import 'package:flutter_test/flutter_test.dart';
import 'package:po_kalkulator_p2p/features/po/cps_lambang.dart';

void main() {
  test('contoh Wingchun: nama, satuan, qty persis', () {
    final b = parseCpsLambang('#0.30 span /4m a "50')!;
    expect(b.nama, '0.30 span');
    expect(b.satuan, '4m a');
    expect(b.qty, 50);
    expect(b.harga, 0);
    expect(b.varian, '');
  });

  test('tidak harus urut, hasilnya sama', () {
    for (final teks in [
      '"50 /4m a #0.30 span',
      '/4m a #0.30 span "50',
      '#0.30 span x50 /4m a',
    ]) {
      final b = parseCpsLambang(teks)!;
      expect(b.nama, '0.30 span', reason: teks);
      expect(b.satuan, '4m a', reason: teks);
      expect(b.qty, 50, reason: teks);
    }
  });

  test('tidak harus lengkap, sisanya kosong/0/qty 1', () {
    final a = parseCpsLambang('#0.30 span "50')!;
    expect(a.satuan, '');
    expect(a.harga, 0);
    expect(a.qty, 50);

    final b = parseCpsLambang('#0.30 span /4m a')!;
    expect(b.qty, 1);
    expect(b.harga, 0);
  });

  test('lengkap: kode, kategori, varian, harga, POT', () {
    final b = parseCpsLambang(
        '!KNL-C7570 #Kanal C7570 ~Besi @Putih /ikat =121660 x10 %10')!;
    expect(b.kode, 'KNL-C7570');
    expect(b.nama, 'Kanal C7570');
    expect(b.kategori, 'Besi');
    expect(b.varian, 'Putih');
    expect(b.satuan, 'ikat');
    expect(b.harga, 121660);
    expect(b.qty, 10);
    expect(b.pot, 10);
  });

  test('harga bertitik ribuan dan qty koma desimal', () {
    final b = parseCpsLambang('#Semen Gresik /sak =65.000 x2,5')!;
    expect(b.harga, 65000);
    expect(b.qty, 2.5);
  });

  test('kutip lengkung dari keyboard/WA tetap qty', () {
    final b = parseCpsLambang('#0.30 span /4m a “50')!;
    expect(b.qty, 50);
  });

  test('baris format lama bukan Lambang', () {
    expect(parseCpsLambang('Semen Gresik 2 sak 65000'), isNull);
    expect(parseCpsLambang('Paku 3 kilo'), isNull);
    expect(parseCpsLambang(''), isNull);
  });
}
