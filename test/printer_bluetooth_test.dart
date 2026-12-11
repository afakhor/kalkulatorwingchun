import 'package:flutter_test/flutter_test.dart';
import 'package:po_kalkulator_p2p/features/nota/printer_bluetooth.dart';

// Tes byte ESC/POS (tanpa printer sungguhan).
void main() {
  test('struk diawali reset printer dan diakhiri potong kertas', () {
    final b = escPosStruk(['TOKO', 'INFO', 'Sub Total   500.000']);
    expect(b.sublist(0, 2), [0x1B, 0x40]); // ESC @
    expect(b.sublist(b.length - 4), [0x1D, 0x56, 0x42, 0]); // GS V
  });

  test('tiap baris diakhiri enter, huruf aneh jadi ?', () {
    final b = escPosStruk(['a', 'b', 'Rp 1•2']);
    expect(b.where((x) => x == 0x0A).length, 3);
    expect(String.fromCharCodes(b).contains('Rp 1?2'), true);
  });

  test('2 baris pertama dan TOTAL dicetak tebal', () {
    final b = escPosStruk(['TOKO', 'INFO', 'biasa', 'TOTAL  Rp 9']);
    var tebalOn = 0;
    for (var i = 0; i + 2 < b.length; i++) {
      if (b[i] == 0x1B && b[i + 1] == 0x45 && b[i + 2] == 1) tebalOn++;
    }
    expect(tebalOn, 3);
  });
}
