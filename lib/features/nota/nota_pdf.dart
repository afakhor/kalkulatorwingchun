import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../po/po_models.dart';
import '../calculator/po_calculator.dart';
import '../../core/formatter.dart';
import 'nota_hash.dart';
import 'nota_pengaman.dart';
import 'nota_pola_aman.dart';

// PDF FAKTUR - layout SAMA PERSIS dengan NotaPreview
// Batch & ED + Disc HAPUS. Harga = Harga ACUAN (Harga Satuan x Unit). No. Telp = No. WA.

// FIX gambar: angka PDF pakai font angka kalkulator (Courier monospaced,
// rata kanan), BUKAN matrixdot. PDF tidak bisa pakai CustomPainter Flutter,
// jadi Courier yang dipakai sebagai font angka.
pw.TextStyle _fontAngkaPdf({double size = 10, bool bold = false}) => pw.TextStyle(font: pw.Font.courier(), fontSize: size, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal);
String _angkaPdf(num v) => 'Rp ${formatHasil(v.toDouble())}';

// PAPAN BLOKIR — hanya tampil kalau tampilkanBlokir = true (verifikasi gagal).
// Form nota TIDAK diubah: papan ini hanya lapisan di ATAS form, menutupi
// tabel + catatan + total + tanda tangan (area yang dilingkari merah).
// Catatan: font bawaan PDF (Helvetica) tidak punya emoji, jadi di PDF emoji
// 🙏 dan 🔎 diganti teks biasa ('>' ). Di Preview Flutter, emoji tetap tampil.
pw.Widget _papanBlokirPdf() {
  const putih = PdfColors.white;
  final merah = PdfColor.fromInt(0xFFC80000);
  pw.Widget teks(String t, {double size = 14, bool bold = false}) => pw.Text(
        t,
        style: pw.TextStyle(color: putih, fontSize: size, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal),
        textAlign: pw.TextAlign.center,
      );
  return pw.Container(
    color: merah,
    padding: const pw.EdgeInsets.symmetric(horizontal: 16, vertical: 20),
    child: pw.Column(
      mainAxisAlignment: pw.MainAxisAlignment.center,
      children: [
        teks('MOHON MAAF', size: 22, bold: true),
        pw.SizedBox(height: 8),
        teks('DEMI KENYAMANAN', size: 13, bold: true),
        teks('& KEAMANAN PENGGUNA,', size: 13, bold: true),
        teks('FAKTUR INI DILINDUNGI', size: 15, bold: true),
        teks('THIS INVOICE IS PROTECTED', size: 11, bold: true),
        pw.SizedBox(height: 12),
        pw.Container(height: 1, color: putih),
        pw.SizedBox(height: 12),
        teks('> minta Faktur Asli ke Toko', size: 12),
        teks('> mohon hubungi nomor ini: 082111122041', size: 12),
      ],
    ),
  );
}

// ===========================================================================
// PENGAMAN VISUAL PDF (bahan dari nota_pola_aman.dart, sama dengan Preview)
// Catatan: font PDF bawaan (Helvetica) cuma kenal huruf Latin dasar,
// jadi pemisah '•' diganti '·' di PDF supaya tidak error.
// ===========================================================================
const _pemisahPdf = '·';

// Font PDF bawaan cuma Latin-1: tanda '÷' aman, tapi jaga-jaga huruf
// lain di luar Latin-1 diganti '?' supaya PDF tidak error.
String _latin1(String t) => String.fromCharCodes(t.runes.map((r) => r <= 0xFF ? r : 0x3F));

// Lapis 1: GUILLOCHE — garis lengkung biru muda tipis di belakang halaman.
pw.Widget _guillochePdf(int bibit) => pw.CustomPaint(
      painter: (PdfGraphics kanvas, PdfPoint ukuran) {
        kanvas
          ..setStrokeColor(PdfColor.fromInt(0xFFC9D8EA))
          ..setLineWidth(0.3);
        for (final garis in polaGuilloche(bibit, ukuran.x, ukuran.y)) {
          kanvas.moveTo(garis.first.x, garis.first.y);
          for (final t in garis.skip(1)) {
            kanvas.lineTo(t.x, t.y);
          }
        }
        kanvas.strokePath();
      },
    );

// Lapis 2: MICROTEXT — garis pemisah yang sebenarnya tulisan 3,2 pt.
pw.Widget _microPdf(String teks) => pw.Text(
      ulangi(teks, 600),
      maxLines: 1,
      softWrap: false,
      overflow: pw.TextOverflow.clip,
      style: pw.TextStyle(fontSize: 3.2, color: PdfColor.fromInt(0xFF6B7F99)),
    );

// Lapis 5: PITA CEK — kebaca mata normal (6 pt), warna biru tua.
pw.Widget _pitaPdf(String teks) => pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.symmetric(vertical: 2, horizontal: 4),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColor.fromInt(0xFF3A4F6B), width: 0.5),
      ),
      child: pw.Text(teks,
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(fontSize: 6, fontWeight: pw.FontWeight.bold, color: PdfColor.fromInt(0xFF3A4F6B))),
    );

// Lapis 6: TEKS IRIS — tulisan + garis putih tipis yang mengiris hurufnya.
pw.Widget _irisPdf(pw.Widget teks, int bibit, double size) => pw.Stack(children: [
      teks,
      pw.Positioned.fill(
        child: pw.CustomPaint(
          painter: (PdfGraphics kanvas, PdfPoint ukuran) {
            kanvas
              ..setStrokeColor(PdfColors.white)
              ..setLineWidth(size * 0.045);
            for (final g in garisPotong(bibit, ukuran.x, ukuran.y, size / 3.5)) {
              kanvas.moveTo(g.first.x, g.first.y);
              for (final t in g.skip(1)) {
                kanvas.lineTo(t.x, t.y);
              }
            }
            kanvas.strokePath();
          },
        ),
      ),
    ]);

// Lapis 4: WATERMARK TIPIS — teks miring berulang, opacity 4%, menutupi
// semua isi faktur (termasuk di atas angka). Mata hampir tidak lihat.
pw.Widget _watermarkTipisPdf(String teks) => pw.ClipRect(
      child: pw.OverflowBox(
        maxWidth: 1400,
        maxHeight: 1400,
        child: pw.Opacity(
          opacity: 0.04,
          child: pw.Transform.rotate(
            angle: 0.5,
            child: pw.Column(children: [
              for (var i = 0; i < 46; i++)
                pw.Padding(
                  padding: pw.EdgeInsets.only(left: (i % 2) * 70.0, bottom: 14),
                  child: pw.Text(
                    ulangi(teks, 260),
                    maxLines: 1,
                    softWrap: false,
                    overflow: pw.TextOverflow.clip,
                    style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColor.fromInt(0xFF1A2A44)),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );

Future<File> buatPDFNota(PoOrder po, Directory dir, {String namaToko = 'BASKORO WINGCHUN', String? garam, bool tampilkanBlokir = false}) async {
  final h = hitungPO(po);
  final pdf = pw.Document();
  final telp = po.customer.nomorWA.trim();
  // Nomor aman: 'B.W - 000001B.I-GARAM-CEK'. Garam diprioritaskan dari
  // parameter (Preview meneruskan garam yang sama supaya nomor di Preview
  // dan di PDF persis sama), lalu dari po.kodeAcak yang tersimpan.
  // Kalau tidak ada keduanya, diacak sekali untuk PDF ini.
  final g = garam ?? (po.kodeAcak.isNotEmpty ? po.kodeAcak : acakGaram());
  final nomor = nomorAman(po, g, namaToko);
  // AUTO-VERIFIKASI: papan merah muncul sendiri kalau segel PO tidak cocok
  // dengan isinya (PO hasil edit liar / restore dari file yang diubah).
  // Pemanggil tidak perlu lagi mengoper tampilkanBlokir.
  final blokir = tampilkanBlokir || !segelCocok(po, namaToko);
  // Bahan pengaman visual: teks microtext + watermark dari data faktur ini.
  final micro = teksMicro(namaToko: namaToko, nomor: nomor, total: h.totalAkhir, pelanggan: po.customer.namaOrang, pemisah: _pemisahPdf);
  final wm = teksWatermark(namaToko: namaToko, nomor: nomor, totalRp: _angkaPdf(h.totalAkhir), pemisah: _pemisahPdf);
  final pita = teksPitaCek(namaToko: namaToko, nomor: nomor, totalRp: _angkaPdf(h.totalAkhir), pelanggan: po.customer.namaOrang, jumlahBarang: po.items.length, pemisah: _pemisahPdf);
  pdf.addPage(pw.Page(
    pageTheme: pw.PageTheme(
      // Lapis 1: guilloche DI BELAKANG isi faktur.
      buildBackground: (c) => pw.FullPage(ignoreMargins: true, child: _guillochePdf(bibitDari(nomor))),
      // Lapis 4: watermark tipis DI DEPAN isi faktur.
      buildForeground: (c) => pw.FullPage(ignoreMargins: true, child: _watermarkTipisPdf(wm)),
    ),
    build: (c) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            _irisPdf(pw.Text(namaToko, style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold)), bibitDari(nomor) + 1, 22),
            _irisPdf(pw.Text('BABE INFO', style: const pw.TextStyle(fontSize: 12)), bibitDari(nomor) + 2, 12),
          ]),
          _irisPdf(pw.Text('FAKTUR', style: pw.TextStyle(fontSize: 28, fontWeight: pw.FontWeight.bold)), bibitDari(nomor) + 3, 28),
        ]),
        pw.SizedBox(height: 4),
        _microPdf(micro), // Lapis 2: microtext di bawah kop
        pw.SizedBox(height: 2),
        _pitaPdf(pita), // Lapis 5: pita cek di bawah kop
        pw.SizedBox(height: 8),
        pw.Row(children: [
          pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            _irisPdf(pw.Text('Nama Pelanggan : ${po.customer.namaOrang}'), bibitDari(nomor) + 4, 11),
            if (telp.isNotEmpty) pw.Text('No. Telp : $telp'),
          ])),
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text('Tanggal : ${formatTanggal(po.tanggal)}'),
            pw.Text('No. Faktur : $nomor', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          ]),
        ]),
        pw.SizedBox(height: 6),
        _microPdf(micro), // Lapis 2: microtext di atas tabel
        pw.SizedBox(height: 6),
        // Stack: isi form + (kalau verifikasi gagal) papan blokir di atasnya.
        pw.Stack(children: [
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Table(
              border: pw.TableBorder.all(width: 0.8),
              columnWidths: {0: const pw.FixedColumnWidth(26), 1: const pw.FlexColumnWidth(3), 2: const pw.FixedColumnWidth(34), 3: const pw.FixedColumnWidth(44), 4: const pw.FixedColumnWidth(78), 5: const pw.FixedColumnWidth(86), 6: const pw.FlexColumnWidth(2)},
              children: [
                pw.TableRow(children: [
                  for (final t in ['No', 'Nama Barang', 'Qty', 'Satuan', 'Harga', 'Subtotal', 'Keterangan'])
                    pw.Container(padding: pw.EdgeInsets.all(6), color: PdfColors.grey200, child: pw.Text(t, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
                ]),
                ...List.generate(po.items.length, (idx) {
                  final i = po.items[idx];
                  final sub = i.qty * i.hargaSatuan - i.diskonItem;
                  return pw.TableRow(children: [
                    pw.Container(padding: pw.EdgeInsets.all(6), child: pw.Text('${idx + 1}', textAlign: pw.TextAlign.center)),
                    pw.Container(padding: pw.EdgeInsets.all(6), child: pw.Text(i.namaBarang)),
                    pw.Container(padding: pw.EdgeInsets.all(6), child: pw.Text(formatHasil(i.qty.toDouble()), textAlign: pw.TextAlign.center)),
                    // FIX gambar (lingkaran oranye): Satuan di PDF diisi, sama seperti Preview.
                    pw.Container(padding: pw.EdgeInsets.all(6), child: pw.Text(i.satuan)),
                    pw.Container(padding: pw.EdgeInsets.all(6), alignment: pw.Alignment.centerRight, child: pw.Text(_angkaPdf(i.hargaSatuan), style: _fontAngkaPdf(size: 10))),
                    pw.Container(padding: pw.EdgeInsets.all(6), alignment: pw.Alignment.centerRight, child: pw.Text(_angkaPdf(sub), style: _fontAngkaPdf(size: 10))),
                    // Kolom Keterangan: step hitungan baris ini (auto dari form PO).
                    pw.Container(padding: pw.EdgeInsets.all(6), child: pw.Text(_latin1(i.keterangan), style: const pw.TextStyle(fontSize: 8))),
                  ]);
                }),
              ],
            ),
            pw.SizedBox(height: 3),
            _microPdf(micro), // Lapis 2: microtext di bawah tabel
            pw.SizedBox(height: 5),
            pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text('Catatan :', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                pw.Text(po.catatan.isEmpty ? 'Terima kasih. Telah berkurang, semoga sehat selalu.' : po.catatan),
                pw.SizedBox(height: 16),
              ])),
              pw.SizedBox(width: 12),
              pw.SizedBox(width: 220, child: pw.Column(children: [
                pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text('Total'), pw.Text(_angkaPdf(h.totalAkhir + po.diskonTotal - po.ongkir), style: _fontAngkaPdf(size: 10))]),
                pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text('Diskon'), pw.Text(_angkaPdf(po.diskonTotal), style: _fontAngkaPdf(size: 10))]),
                pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text('Pajak'), pw.Text(_angkaPdf(0), style: _fontAngkaPdf(size: 10))]),
                pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text('Grand Total', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)), _irisPdf(pw.Text(_angkaPdf(h.totalAkhir), style: _fontAngkaPdf(size: 12, bold: true)), bibitDari(nomor) + 5, 12)]),
                pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text('DP'), pw.Text(_angkaPdf(po.dp), style: _fontAngkaPdf(size: 10))]),
                pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text('Sisa Bayar'), pw.Text(_angkaPdf(h.sisaBayar), style: _fontAngkaPdf(size: 10))]),
              ])),
            ]),
            pw.SizedBox(height: 6),
            // Lapis 3: TERBILANG — total ditulis juga dalam huruf.
            pw.Text('Terbilang : # ${terbilangRupiah(h.totalAkhir)} #', style: pw.TextStyle(fontSize: 9, fontStyle: pw.FontStyle.italic)),
            pw.SizedBox(height: 4),
            _microPdf(micro), // Lapis 2: microtext di atas tanda tangan
            pw.SizedBox(height: 2),
            _pitaPdf(pita), // Lapis 5: pita cek di atas tanda tangan
            pw.SizedBox(height: 8),
            // FIX gambar (lingkaran biru): blok tanda tangan di PDF, sama seperti Preview.
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
              children: [
                pw.Column(children: [
                  pw.Text('Penerima,'),
                  pw.SizedBox(height: 28),
                  pw.Text('( ..................... )'),
                ]),
                pw.Column(children: [
                  pw.Text('Hormat Kami,'),
                  pw.SizedBox(height: 28),
                  pw.Text('( $namaToko )'),
                ]),
              ],
            ),
          ]),
          if (blokir)
            pw.Positioned(top: 0, left: 0, right: 0, bottom: 0, child: _papanBlokirPdf()),
        ]),
        // TANDA HANYA UNTUK AI (tidak kelihatan user): teks PUTIH di atas
        // kertas PUTIH, di lapisan teks PDF. AI yang ekstrak teks dari file
        // PDF membacanya; mata user + hasil print tidak melihat apa-apa.
        // Pakai teksPeringatanAI dari nota_pengaman.dart, jadi import-nya
        // tidak lagi unused. Fungsi PDF syncfusion di nota_pengaman
        // (gambarPengamanPdf / tandaAIMetadataPdf) TIDAK dipakai di sini,
        // karena file ini pakai package:pdf (pw.*) — beda tipe PdfPage.
        pw.Text(
          teksPeringatanAI,
          style: const pw.TextStyle(color: PdfColors.white, fontSize: 6),
        ),
      ],
    ),
  ));
  final f = File('${dir.path}/${po.id}.pdf');
  await f.writeAsBytes(await pdf.save());
  return f;
}

// FIX SHARE WA PDF: buat file di getTemporaryDirectory, pakai Share.shareXFiles
// Jangan pakai path_provider getApplicationDocumentsDirectory yang kadang WA tidak bisa baca,
// dan jangan pakai Share.share (teks) untuk PDF.
Future<void> shareNotaPdf(PoOrder po, {String namaToko = 'BASKORO WINGCHUN', String? garam, bool tampilkanBlokir = false}) async {
  final dir = await getTemporaryDirectory();
  final file = await buatPDFNota(po, dir, namaToko: namaToko, garam: garam, tampilkanBlokir: tampilkanBlokir);
  // Pastikan file benar-benar ada sebelum share
  if (!await file.exists()) throw Exception('PDF gagal dibuat');
  await Share.shareXFiles(
    [XFile(file.path, name: '${po.id}.pdf', mimeType: 'application/pdf')],
    text: 'FAKTUR ${po.id} - ${po.customer.namaOrang}\nGrand Total: ${formatRupiah(hitungPO(po).totalAkhir.toInt())}',
    subject: 'FAKTUR ${po.id}',
  );
}
