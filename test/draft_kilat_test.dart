import 'package:flutter_test/flutter_test.dart';
import 'package:po_kalkulator_p2p/features/po/draft_kilat.dart';

void main() {
  test('draft banyak varian, harga, dan satuan', () {
    final d = parseDraftKilat('''
Kanal C7570
@Putih 12166 btg
+ikat x10 btg
+dus x50 btg = 580000
@Hitam 12.500 btg
+ikat x10 btg
+dus x50 btg
''');
    expect(d.nama, 'Kanal C7570');
    expect(d.varian.length, 2);
    expect(d.varian[0].nama, 'Putih');
    expect(d.varian[0].harga, 12166);
    expect(d.varian[0].satuanDasar, 'btg');
    expect(d.varian[0].satuan.length, 2);
    expect(d.varian[0].satuan[0].nama, 'ikat');
    expect(d.varian[0].satuan[0].op, 'x');
    expect(d.varian[0].satuan[0].isi, 10);
    expect(d.varian[0].satuan[0].unit, 'btg');
    expect(d.varian[0].satuan[0].nominalManual, isNull);
    expect(d.varian[0].satuan[1].nominalManual, 580000);
    expect(d.varian[1].nama, 'Hitam');
    expect(d.varian[1].harga, 12500);
    expect(d.varian[1].satuan[1].nominalManual, isNull);
  });

  test('ops bagi, spasi longgar, nominal bertitik', () {
    final d = parseDraftKilat('Paku\n@ 1kg 20000 kg\n+ons ÷ 10 kg = 2.500');
    expect(d.varian.single.nama, '1kg');
    expect(d.varian.single.satuan.single.op, '÷');
    expect(d.varian.single.satuan.single.isi, 10);
    expect(d.varian.single.satuan.single.nominalManual, 2500);
  });

  test('tulis balik lalu urai lagi hasilnya sama', () {
    const teks =
        'Kanal C7570\n'
        '@Putih 12166 btg\n'
        '+ikat x10 btg\n'
        '+dus x50 btg = 580000\n'
        '@Hitam 12500 btg\n'
        '+dus x50 btg';
    final d = parseDraftKilat(draftKilatKeTeks(parseDraftKilat(teks)));
    expect(d.nama, 'Kanal C7570');
    expect(d.varian.length, 2);
    expect(d.varian[0].satuan[1].nominalManual, 580000);
    expect(d.varian[1].harga, 12500);
  });

  test('draft kosong aman', () {
    final d = parseDraftKilat('');
    expect(d.nama, '');
    expect(d.varian, isEmpty);
  });
}
