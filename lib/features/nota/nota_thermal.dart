import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/formatter.dart';
import '../calculator/po_calculator.dart';
import '../po/po_models.dart';
import 'nota_hash.dart';
import 'nota_pola_aman.dart';
import 'printer_bluetooth.dart';

// ===========================================================================
// PRINT THERMAL (struk kertas kecil) — 2026-12-10
//
// Cara kerjanya, bahasa manusia:
// 1. Struk thermal = kertas sempit. Isinya disusun jadi BARIS TEKS dengan
//    jumlah huruf per baris yang pas untuk lebar kertas (kolom).
//    58 mm muat 32 huruf, 80 mm muat 48 huruf, dst. Ini yang bikin rapi:
//    angka rata kanan, garis pemisah pas selebar kertas.
// 2. UPDATE 2026-12-10 malam: tombol Print LANGSUNG kirim baris teks itu
//    ke printer thermal Bluetooth (bahasa ESC/POS, lihat
//    printer_bluetooth.dart). Tanpa PDF, tanpa RawBT.
// 3. pdfThermalBytes() tetap ada (dipakai tes & cadangan), tapi tidak
//    dipakai tombol lagi.
// Ukuran kertas terakhir yang dipilih disimpan, jadi besok tidak perlu
// pilih lagi.
//
// Bandingan C++: barisStruk() mirip fungsi yang mengisi
// std::vector<std::string>, lalu tiap string di-printf ke printer.
// ===========================================================================

class UkuranKertas {
  final String nama;
  final double lebarMm; // lebar kertas
  final double cetakMm; // lebar area yang benar-benar bisa dicetak
  final int kolom; // jumlah huruf per baris
  const UkuranKertas(this.nama, this.lebarMm, this.cetakMm, this.kolom);
}

const ukuranThermal = <UkuranKertas>[
  UkuranKertas('Kecil', 58, 48, 32),
  UkuranKertas('Sedang', 76, 64, 42),
  UkuranKertas('Besar', 80, 72, 48),
  UkuranKertas('Large', 112, 104, 64),
];

const _kunciUkuran = 'thermal_ukuran';

// ---------- alat bantu teks ----------

String _titik(num v) {
  final neg = v < 0;
  final s = v.abs().round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  return neg ? '-$b' : b.toString();
}

/// Pecah teks panjang jadi beberapa baris selebar [lebar] huruf,
/// sebisa mungkin memotong di spasi. [indent] = spasi di depan tiap baris,
/// [gantung] = spasi tambahan untuk baris ke-2 dst (biar sejajar setelah "1. ").
List<String> bungkus(String teks, int lebar, {int indent = 0, int gantung = 0}) {
  final hasil = <String>[];
  var sisa = teks.trim();
  while (true) {
    final depan = ' ' * (indent + (hasil.isEmpty ? 0 : gantung));
    final muat = lebar - depan.length;
    if (sisa.length <= muat) {
      if (sisa.isNotEmpty || hasil.isEmpty) hasil.add(depan + sisa);
      return hasil;
    }
    var potong = sisa.lastIndexOf(' ', muat);
    if (potong <= 0) potong = muat;
    hasil.add(depan + sisa.substring(0, potong).trimRight());
    sisa = sisa.substring(potong).trimLeft();
  }
}

/// Susun potongan frasa jadi baris sepanjang [lebar] huruf. Potongan tidak
/// dibelah, kecuali satu potongan sendiri lebih panjang dari kertas.
List<String> susunFrasa(List<String> potongan, int lebar) {
  final hasil = <String>[];
  var baris = '';
  for (final p in potongan) {
    final coba = baris.isEmpty ? p : '$baris $p';
    if (coba.length <= lebar) {
      baris = coba;
      continue;
    }
    if (baris.isNotEmpty) hasil.add(baris);
    if (p.length > lebar) {
      final pecah = bungkus(p, lebar);
      hasil.addAll(pecah.take(pecah.length - 1));
      baris = pecah.last;
    } else {
      baris = p;
    }
  }
  if (baris.isNotEmpty) hasil.add(baris);
  return hasil;
}

String _tengah(String t, int lebar) {
  if (t.length >= lebar) return t;
  final kiri = (lebar - t.length) ~/ 2;
  return (' ' * kiri) + t;
}

/// Label di kiri, nilai di kanan, diisi spasi di tengah.
String kiriKanan(String kiri, String kanan, int lebar) {
  final spasi = lebar - kiri.length - kanan.length;
  if (spasi >= 1) return kiri + (' ' * spasi) + kanan;
  // Kepanjangan: nilai turun ke baris sendiri, rata kanan.
  return '$kiri\n${kanan.padLeft(lebar)}';
}

// ---------- isi struk ----------

/// Susun seluruh isi struk jadi daftar baris teks.
/// [blokir] = segel tidak cocok -> rincian diganti peringatan (sama
/// seperti papan merah di Preview/PDF).
List<String> barisStruk(
  PoOrder po, {
  required int kolom,
  required String nomor,
  String namaToko = 'BASKORO WINGCHUN',
  bool blokir = false,
}) {
  final h = hitungPO(po);
  final garis = '-' * kolom;
  final garisTebal = '=' * kolom;
  final b = <String>[];
  void tambah(String s) => b.addAll(s.split('\n'));

  b.add(_tengah(namaToko, kolom));
  b.add(_tengah('BABE INFO', kolom));
  b.add(garisTebal);
  b.add(_tengah('FAKTUR', kolom));
  for (final s in bungkus('No: $nomor', kolom)) {
    b.add(s);
  }
  b.add('Tgl: ${formatTanggal(po.tanggal)}');
  for (final s in bungkus('Pelanggan: ${po.customer.namaOrang}', kolom)) {
    b.add(s);
  }
  final telp = po.customer.nomorWA.trim();
  if (telp.isNotEmpty) b.add('Telp: $telp');
  b.add(garis);

  if (blokir) {
    for (final s in [
      'MOHON MAAF',
      'FAKTUR INI DILINDUNGI',
      'minta Faktur Asli ke Toko',
    ]) {
      b.add(_tengah(s, kolom));
    }
    b.add(garis);
    return b;
  }

  for (var i = 0; i < po.items.length; i++) {
    final it = po.items[i];
    final sub = it.qty * it.hargaSatuan - it.diskonItem;
    for (final s in bungkus('${i + 1}. ${it.namaBarang}', kolom, gantung: 3)) {
      b.add(s);
    }
    tambah(kiriKanan(
        '   ${_titik(it.qty)} ${it.satuan} x ${_titik(it.hargaSatuan)}',
        _titik(sub),
        kolom));
    if (it.keterangan.isNotEmpty) {
      for (final s in bungkus('Ket: ${it.keterangan}', kolom, indent: 3)) {
        b.add(s);
      }
    }
  }
  b.add(garis);
  tambah(kiriKanan('Sub Total', _titik(h.subtotal), kolom));
  if (po.diskonTotal != 0) {
    tambah(kiriKanan('Diskon', '-${_titik(po.diskonTotal)}', kolom));
  }
  if (po.ongkir != 0) tambah(kiriKanan('Biaya Kirim', _titik(po.ongkir), kolom));
  b.add(garisTebal);
  tambah(kiriKanan('TOTAL', 'Rp ${_titik(h.totalAkhir)}', kolom));
  b.add(garisTebal);
  if (po.dp != 0) tambah(kiriKanan('DP', _titik(po.dp), kolom));
  tambah(kiriKanan('Sisa Bayar', 'Rp ${_titik(h.sisaBayar)}', kolom));
  b.add('');
  for (final s in bungkus('# ${terbilangRupiah(h.totalAkhir)} #', kolom)) {
    b.add(s);
  }
  if (po.catatan.trim().isNotEmpty) {
    b.add('');
    for (final s in bungkus('Catatan: ${po.catatan.trim()}', kolom)) {
      b.add(s);
    }
  }
  b.add(garis);
  // Penutup struk: 2 kalimat singkat. Tiap kalimat dipecah jadi potongan
  // frasa yang TIDAK boleh terbelah (nama toko tetap utuh), lalu disusun
  // per baris sepenuh lebar kertas dan ditaruh di tengah.
  for (final kalimat in [
    ['Terima kasih telah', 'berbelanja di', '$namaToko,', 'mohon periksa', 'barang saat diterima.'],
    ['Semoga berkah dan', 'sukses selalu,', 'sampai jumpa lagi.'],
  ]) {
    for (final s in susunFrasa(kalimat, kolom)) {
      b.add(_tengah(s, kolom));
    }
  }
  return b;
}

// ---------- PDF selebar kertas thermal ----------

/// Isi PDF struk (bytes). Dipisah dari penyimpanan file supaya bisa dites.
Future<Uint8List> pdfThermalBytes(
  PoOrder po,
  UkuranKertas k, {
  required String nomor,
  String namaToko = 'BASKORO WINGCHUN',
  bool blokir = false,
}) async {
  final baris = barisStruk(po,
      kolom: k.kolom, nomor: nomor, namaToko: namaToko, blokir: blokir);
  // Courier: lebar 1 huruf = 0.6 x ukuran font. Ukuran font dihitung
  // supaya [kolom] huruf pas memenuhi lebar cetak.
  final lebarPt = k.cetakMm * PdfPageFormat.mm;
  final font = lebarPt / (k.kolom * 0.6);
  final tinggiBaris = font * 1.25;
  final margin = (k.lebarMm - k.cetakMm) / 2 * PdfPageFormat.mm;
  final tinggi = baris.length * tinggiBaris + 2 * margin + 12 * PdfPageFormat.mm;
  final format = PdfPageFormat(k.lebarMm * PdfPageFormat.mm, tinggi,
      marginLeft: margin, marginRight: margin, marginTop: margin, marginBottom: margin);

  final pdf = pw.Document();
  final gaya = pw.TextStyle(font: pw.Font.courier(), fontSize: font, lineSpacing: 0);
  final tebal = pw.TextStyle(font: pw.Font.courierBold(), fontSize: font);
  pdf.addPage(pw.Page(
    pageFormat: format,
    build: (c) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < baris.length; i++)
          pw.SizedBox(
            height: tinggiBaris,
            child: pw.Text(
              // Font PDF bawaan cuma kenal huruf Latin dasar.
              String.fromCharCodes(baris[i].runes.map((r) => r <= 0xFF ? r : 0x3F)),
              style: (i < 2 || baris[i].contains('TOTAL')) ? tebal : gaya,
            ),
          ),
      ],
    ),
  ));
  return pdf.save();
}

Future<File> buatPdfThermal(
  PoOrder po,
  UkuranKertas k, {
  required String nomor,
  String namaToko = 'BASKORO WINGCHUN',
  bool blokir = false,
}) async {
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}/struk-${po.id}-${k.lebarMm.round()}mm.pdf');
  await f.writeAsBytes(await pdfThermalBytes(po, k,
      nomor: nomor, namaToko: namaToko, blokir: blokir));
  return f;
}

// ---------- Layar pilih ukuran + preview struk ----------

Future<void> tampilkanPrintThermal(
  BuildContext context,
  PoOrder po, {
  required String garam,
  String namaToko = 'BASKORO WINGCHUN',
  bool blokir = false,
}) async {
  final prefs = await SharedPreferences.getInstance();
  var idx = (prefs.getInt(_kunciUkuran) ?? 0).clamp(0, ukuranThermal.length - 1);
  if (!context.mounted) return;
  // Segel dihitung ulang dari isi editor saat ini (sama seperti PDF/Share).
  final poSah = po.copyWith(segel: segelUntuk(po, namaToko));
  final nomor = nomorAman(poSah, garam, namaToko);
  var namaPrinter = await namaPrinterTersimpan();
  var status = '';
  var sibuk = false;
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
      final k = ukuranThermal[idx];
      final baris = barisStruk(poSah,
          kolom: k.kolom, nomor: nomor, namaToko: namaToko, blokir: blokir);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Print Thermal',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 4, alignment: WrapAlignment.center, children: [
              for (var i = 0; i < ukuranThermal.length; i++)
                ChoiceChip(
                  label: Text('${ukuranThermal[i].nama} ${ukuranThermal[i].lebarMm.round()}mm'),
                  selected: i == idx,
                  onSelected: (_) {
                    setSheet(() => idx = i);
                    prefs.setInt(_kunciUkuran, i);
                  },
                ),
            ]),
            const SizedBox(height: 8),
            // Preview: kertas putih, lebarnya sebanding ukuran kertas asli.
            Flexible(
              child: Container(
                color: const Color(0xFFE0E0E0),
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                child: SingleChildScrollView(
                  child: Center(
                    child: FractionallySizedBox(
                      widthFactor: (k.lebarMm / 112).clamp(0.5, 1.0),
                      child: Container(
                        color: Colors.white,
                        padding: const EdgeInsets.all(6),
                        child: FittedBox(
                          fit: BoxFit.fitWidth,
                          alignment: Alignment.topLeft,
                          child: Text(
                            baris.map((s) => s.padRight(k.kolom)).join('\n'),
                            style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                                height: 1.25,
                                color: Colors.black),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            // Printer tersimpan + tombol pilih/ganti printer.
            Row(children: [
              const Icon(Icons.bluetooth, size: 18, color: Colors.blue),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  (namaPrinter ?? '').isEmpty
                      ? 'Printer: belum dipilih'
                      : 'Printer: $namaPrinter',
                  style: const TextStyle(fontSize: 12),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton(
                onPressed: sibuk
                    ? null
                    : () async {
                        final d = await pilihPrinter(
                            ctx, (t) => setSheet(() => status = t));
                        if (d != null) {
                          setSheet(() => namaPrinter = d.name);
                        }
                      },
                child: Text(
                    namaPrinter == null ? 'Pilih printer' : 'Ganti printer'),
              ),
            ]),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                icon: sibuk
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.print),
                label: Text('Print ${k.nama} ${k.lebarMm.round()}mm'),
                // Langsung kirim ke printer Bluetooth (ESC/POS).
                onPressed: sibuk
                    ? null
                    : () async {
                        setSheet(() {
                          sibuk = true;
                          status = '';
                        });
                        await printViaBluetooth(
                            ctx, baris, (t) => setSheet(() => status = t));
                        namaPrinter = await namaPrinterTersimpan();
                        setSheet(() => sibuk = false);
                      },
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                status.isEmpty
                    ? 'Langsung print via Bluetooth. Printer harus sudah di-pairing di Pengaturan HP.'
                    : status,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, color: Colors.black54),
              ),
            ),
          ]),
        ),
      );
    }),
  );
}
