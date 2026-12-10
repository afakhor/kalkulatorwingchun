import 'package:flutter/material.dart';
import '../../core/formatter.dart';
import '../calculator/po_calculator.dart';
import '../po/po_models.dart';
import 'nota_hash.dart';
import 'nota_pdf.dart';
import 'nota_pengaman.dart';
import 'nota_pola_aman.dart';
import 'nota_thermal.dart';

// ===========================================================================
// PENGAMAN VISUAL PREVIEW (bahan dari nota_pola_aman.dart, sama dengan PDF)
// ===========================================================================

// Lapis 1: GUILLOCHE — garis lengkung biru muda tipis DI BELAKANG faktur.
class _GuillochePainter extends CustomPainter {
  final int bibit; // dari nomor faktur -> tiap faktur polanya beda
  const _GuillochePainter(this.bibit);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size); // jangan menggambar keluar faktur
    final kuas = Paint()
      ..color = const Color(0xFFC9D8EA)
      ..strokeWidth = 0.4
      ..style = PaintingStyle.stroke;
    for (final garis in polaGuilloche(bibit, size.width, size.height)) {
      final jalur = Path()..moveTo(garis.first.x, garis.first.y);
      for (final t in garis.skip(1)) {
        jalur.lineTo(t.x, t.y);
      }
      canvas.drawPath(jalur, kuas);
    }
  }

  @override
  bool shouldRepaint(_GuillochePainter lama) => lama.bibit != bibit;
}

// Lapis 4: WATERMARK TIPIS — teks miring berulang DI DEPAN faktur,
// opacity ±4%. Mata hampir tidak lihat, tapi ada di setiap piksel.
class _WatermarkTipisPainter extends CustomPainter {
  final String teks;
  final String? font; // font aplikasi (CustomPainter tidak ikut tema otomatis)
  const _WatermarkTipisPainter(this.teks, this.font);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final tulisan = TextPainter(
      text: TextSpan(
        text: ulangi(teks, 220),
        style: TextStyle(
          fontFamily: font,
          fontSize: 7,
          fontWeight: FontWeight.bold,
          color: const Color(0x0A1A2A44), // 0x0A = sekitar 4% kelihatan
        ),
      ),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    canvas.save();
    // Putar kanvas miring dari tengah faktur.
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(-0.5);
    final jangkau = size.width + size.height; // cukup menutupi sudut-sudut
    var baris = 0;
    for (double y = -jangkau / 2; y < jangkau / 2; y += 12, baris++) {
      tulisan.paint(canvas, Offset(-jangkau / 2 - (baris % 2) * 40, y));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WatermarkTipisPainter lama) =>
      lama.teks != teks || lama.font != font;
}

// Lapis 2: MICROTEXT — garis pemisah yang sebenarnya tulisan super kecil.
Widget _microPreview(String teks) => Text(
      ulangi(teks, 500),
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.clip,
      style: const TextStyle(fontSize: 4.5, color: Color(0xFF6B7F99), height: 1),
    );

// Lapis 5: PITA CEK — kebaca mata normal, bukan microtext.
Widget _pitaPreview(String teks) => Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFF3A4F6B), width: 0.6),
      ),
      child: Text(teks,
          textAlign: TextAlign.center,
          style: const TextStyle(
              fontSize: 7.5,
              fontWeight: FontWeight.bold,
              color: Color(0xFF3A4F6B),
              height: 1.2)),
    );

// Lapis 6: TEKS IRIS — garis putih tipis mengiris huruf (sama dengan PDF).
class _IrisPainter extends CustomPainter {
  final int bibit;
  final double size;
  _IrisPainter(this.bibit, this.size);
  @override
  void paint(Canvas canvas, Size ukuran) {
    final kuas = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = size * 0.035;
    for (final g in garisPotong(bibit, ukuran.width, ukuran.height, size / 3.5)) {
      final jalur = Path()..moveTo(g.first.x, g.first.y);
      for (final t in g.skip(1)) {
        jalur.lineTo(t.x, t.y);
      }
      canvas.drawPath(jalur, kuas);
    }
  }

  @override
  bool shouldRepaint(_IrisPainter lama) => lama.bibit != bibit || lama.size != size;
}

Widget _iris(Widget teks, int bibit, double size) =>
    CustomPaint(foregroundPainter: _IrisPainter(bibit, size), child: teks);

class NotaPreview extends StatefulWidget {
  final PoOrder po;
  final String namaToko;
  final void Function(PoOrder updated)? onChanged;
  // true = verifikasi gagal -> papan blokir merah menutupi tabel + total.
  // Default false: preview normal, form TIDAK berubah.
  final bool tampilkanBlokir;
  const NotaPreview({
    super.key,
    required this.po,
    this.namaToko = 'BASKORO WINGCHUN',
    this.onChanged,
    this.tampilkanBlokir = false,
  });

  @override
  State<NotaPreview> createState() => _NotaPreviewState();
}

class _NotaPreviewState extends State<NotaPreview> {
  late TextEditingController _dpCtrl;
  late TextEditingController _ongkirCtrl;
  late TextEditingController _diskonPersenCtrl;
  late TextEditingController _sisaCtrl;
  bool _editSisa = false;
  // Garam dibuat SEKALI per faktur dan dipakai di Preview + PDF supaya
  // nomor faktur di keduanya persis sama.
  late String _garam;

  @override
  void initState() {
    super.initState();
    _garam = widget.po.kodeAcak.isNotEmpty ? widget.po.kodeAcak : acakGaram();
    _dpCtrl = TextEditingController(text: '${widget.po.dp}');
    _ongkirCtrl = TextEditingController(text: '${widget.po.ongkir}');
    final sub = widget.po.items
        .fold<double>(0, (a, i) => a + i.qty * i.hargaSatuan);
    final persen = sub == 0 ? 0.0 : widget.po.diskonTotal / sub * 100;
    _diskonPersenCtrl = TextEditingController(
        text: persen.toStringAsFixed(persen % 1 == 0 ? 0 : 1));
    _sisaCtrl = TextEditingController(text: '${hitungPO(widget.po).sisaBayar}');
    // PO lama yang belum punya kodeAcak: simpan garam ini sekali saja lewat
    // onChanged, supaya nomor faktur tidak berubah tiap kali dibuka lagi.
    _amankanPoLama();
  }

  void _amankanPoLama() {
    if (widget.po.kodeAcak.isNotEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // PO lama dapat garam baru -> segel juga harus baru (dihitung dari
      // isi + garam baru ini), kalau tidak nomor tercetak tidak bisa diverifikasi.
      final poBaru = PoOrder(
        id: widget.po.id,
        tanggal: widget.po.tanggal,
        customer: widget.po.customer,
        items: widget.po.items,
        catatan: widget.po.catatan,
        dp: widget.po.dp,
        diskonTotal: widget.po.diskonTotal,
        ongkir: widget.po.ongkir,
        status: widget.po.status,
        kodeAcak: _garam,
      );
      widget.onChanged?.call(poBaru.copyWith(segel: segelUntuk(poBaru, widget.namaToko)));
    });
  }

  @override
  void dispose() {
    _dpCtrl.dispose();
    _ongkirCtrl.dispose();
    _diskonPersenCtrl.dispose();
    _sisaCtrl.dispose();
    super.dispose();
  }

  PoOrder get _poNow {
    final sub = widget.po.items
        .fold<double>(0, (a, i) => a + i.qty * i.hargaSatuan);
    final persen =
        double.tryParse(_diskonPersenCtrl.text.replaceAll(',', '.')) ?? 0;
    final diskon = sub * persen / 100;
    final ongkir = double.tryParse(
            _ongkirCtrl.text.replaceAll(RegExp(r'[^0-9.]'), '')) ??
        0;
    final dp =
        double.tryParse(_dpCtrl.text.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0;
    return PoOrder(
      id: widget.po.id,
      tanggal: widget.po.tanggal,
      customer: widget.po.customer,
      items: widget.po.items,
      catatan: widget.po.catatan,
      dp: dp.round(),
      diskonTotal: diskon.round(),
      ongkir: ongkir.round(),
      status: widget.po.status,
      kodeAcak: widget.po.kodeAcak,
      // SEGEL jangan dibuang: _poNow dipakai _apply + share PDF.
      // Kalau segel hilang (''), PO bersegel jadi terbaca 'belum bersegel'.
      segel: widget.po.segel,
    );
  }

  void _apply() {
    final h = hitungPO(_poNow);
    if (!_editSisa) {
      _sisaCtrl.text = '${h.sisaBayar}';
    }
    widget.onChanged?.call(_poNow);
    setState(() {});
  }

  // FIX gambar: angka nota pakai font angka kalkulator (tabular, rata kanan),
  // BUKAN matrixdot. FittedBox bikin angka mengecil sendiri kalau kepanjangan,
  // jadi tidak meluber keluar kolom seperti sebelumnya.
  Widget _angkaNota(num v, {bool tebal = false, double maxW = 78}) {
    const rpW = 16.0;
    final w = (maxW - rpW).clamp(30.0, maxW);
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        const Text('Rp ', style: TextStyle(fontSize: 9)),
        SizedBox(
          width: w,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              formatHasil(v.toDouble()),
              style: TextStyle(
                fontSize: 11,
                fontWeight: tebal ? FontWeight.bold : FontWeight.normal,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              textAlign: TextAlign.right,
            ),
          ),
        ),
      ],
    );
  }

  Widget _editRow(String label, TextEditingController ctrl,
      {String suffix = '', void Function()? onDone}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(label, style: const TextStyle(fontSize: 11)),
        SizedBox(
          width: 110,
          child: TextField(
            controller: ctrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 11),
            decoration: InputDecoration(
              suffixText: suffix,
              suffixStyle: const TextStyle(fontSize: 11),
              border: const OutlineInputBorder(),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              isDense: true,
            ),
            onSubmitted: (_) {
              onDone?.call();
              _apply();
            },
            onChanged: (_) {
              if (label != 'Sisa Bayar') _apply();
            },
          ),
        ),
      ]),
    );
  }

  Widget _sel(String t,
      {bool bold = false, bool kanan = false, double size = 10}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Text(
        t,
        style: TextStyle(
            fontSize: size,
            fontWeight: bold ? FontWeight.bold : FontWeight.normal),
        textAlign: kanan ? TextAlign.right : TextAlign.left,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  // PAPAN BLOKIR — hanya tampil kalau tampilkanBlokir = true (verifikasi gagal).
  // Form nota TIDAK diubah: papan ini hanya lapisan di ATAS form.
  Widget _papanBlokir() {
    const putih = Colors.white;
    const merah = Color(0xFFC80000);
    Widget teks(String t, {double size = 14, bool bold = false}) => Text(
          t,
          style: TextStyle(
              color: putih,
              fontSize: size,
              fontWeight: bold ? FontWeight.bold : FontWeight.normal),
          textAlign: TextAlign.center,
        );
    return Container(
      decoration: BoxDecoration(color: merah, borderRadius: BorderRadius.circular(16)),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          teks('MOHON MAAF 🙏🙏🙏', size: 20, bold: true),
          const SizedBox(height: 8),
          teks('DEMI KENYAMANAN', size: 13, bold: true),
          teks('& KEAMANAN PENGGUNA,', size: 13, bold: true),
          teks('FAKTUR INI DILINDUNGI', size: 15, bold: true),
          teks('THIS INVOICE IS PROTECTED', size: 11, bold: true),
          const SizedBox(height: 12),
          Container(height: 1, color: putih),
          const SizedBox(height: 12),
          teks('🔎 minta Faktur Asli ke Toko', size: 12),
          teks('🔎 mohon hubungi nomor ini: 082111122041', size: 12),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final po = _poNow;
    final h = hitungPO(po);
    // Verifikasi PO yang MASUK (widget.po), bukan hasil edit di Preview.
    // Edit Diskon/DP/Ongkir di sini adalah edit sah lewat aplikasi,
    // jadi tidak boleh memicu papan merah.
    final blokir = widget.tampilkanBlokir || !segelCocok(widget.po, widget.namaToko);
    final telp = po.customer.nomorWA.trim();
    final subtotal =
        po.items.fold<double>(0, (a, i) => a + i.qty * i.hargaSatuan);
    // Nomor aman: 'B.W - 000001B.I-GARAM-CEK'. Dihitung dari isi TERKINI
    // (poNow) supaya kalau Diskon/DP diubah, nomor ikut valid.
    final nomor = nomorAman(po, _garam, widget.namaToko);
    // Bahan pengaman visual (sama dengan PDF).
    final micro = teksMicro(namaToko: widget.namaToko, nomor: nomor, total: h.totalAkhir, pelanggan: po.customer.namaOrang);
    final wm = teksWatermark(namaToko: widget.namaToko, nomor: nomor, totalRp: 'Rp ${formatHasil(h.totalAkhir.toDouble())}');
    final pita = teksPitaCek(namaToko: widget.namaToko, nomor: nomor, totalRp: 'Rp ${formatHasil(h.totalAkhir.toDouble())}', pelanggan: po.customer.namaOrang, jumlahBarang: po.items.length);
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.all(12),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // painter = guilloche di BELAKANG, foregroundPainter = watermark di DEPAN.
        // Tombol PDF di bawah sengaja di LUAR area ini.
        CustomPaint(
          painter: _GuillochePainter(bibitDari(nomor)),
          foregroundPainter: _WatermarkTipisPainter(
              wm, DefaultTextStyle.of(context).style.fontFamily),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _iris(
                      Text(widget.namaToko,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold),
                          maxLines: 2),
                      bibitDari(nomor) + 1,
                      16),
                  const SizedBox(height: 2),
                  _iris(const Text('BABE INFO', style: TextStyle(fontSize: 10)), bibitDari(nomor) + 2, 10),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _iris(
                const Text(
                  'FAKTUR',
                  style: TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold, letterSpacing: 1),
                ),
                bibitDari(nomor) + 3,
                18),
          ]),
          const SizedBox(height: 4),
          _microPreview(micro), // Lapis 2: di bawah kop
          const SizedBox(height: 2),
          _pitaPreview(pita), // Lapis 5: pita cek di bawah kop
          const SizedBox(height: 4),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _iris(
                Text('Nama Pelanggan : ${po.customer.namaOrang}',
                    style: const TextStyle(fontSize: 11)),
                bibitDari(nomor) + 4,
                11),
            if (telp.isNotEmpty)
              Text('No. Telp : $telp', style: const TextStyle(fontSize: 11)),
            Text('Tanggal : ${formatTanggal(po.tanggal)}',
                style: const TextStyle(fontSize: 11)),
            Text('No. Faktur : $nomor',
                style: const TextStyle(
                    fontSize: 11, fontWeight: FontWeight.bold)),
          ]),
          const SizedBox(height: 4),
          _microPreview(micro), // Lapis 2: di atas tabel
          const SizedBox(height: 4),
          // Stack: isi form + (kalau verifikasi gagal) papan blokir di atasnya.
          Stack(children: [
            Column(children: [
              Table(
                border: TableBorder.all(color: Colors.black, width: 0.8),
                columnWidths: const {
                  0: FixedColumnWidth(26),
                  1: FlexColumnWidth(),
                  2: FixedColumnWidth(34),
                  3: FixedColumnWidth(44),
                  4: FixedColumnWidth(68),
                  5: FixedColumnWidth(74),
                  6: FlexColumnWidth(0.8),
                },
                children: [
                  TableRow(children: [
                    for (final t in [
                      'No',
                      'Nama Barang',
                      'Qty',
                      'Satuan',
                      'Harga',
                      'Subtotal',
                      'Ket.'
                    ])
                      Container(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                        color: Colors.grey.shade200,
                        child: Text(
                          t,
                          style: const TextStyle(
                              fontSize: 10, fontWeight: FontWeight.bold),
                          textAlign: t == 'Nama Barang'
                              ? TextAlign.left
                              : TextAlign.center,
                        ),
                      ),
                  ]),
                  ...List.generate(po.items.length, (idx) {
                    final i = po.items[idx];
                    final sub = i.qty * i.hargaSatuan - i.diskonItem;
                    return TableRow(children: [
                      _sel('${idx + 1}'),
                      _sel(i.namaBarang),
                      _sel(formatHasil(i.qty.toDouble()), kanan: true),
                      _sel(i.satuan, kanan: false),
                      Container(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                        alignment: Alignment.centerRight,
                        child: _angkaNota(i.hargaSatuan, maxW: 62),
                      ),
                      Container(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                        alignment: Alignment.centerRight,
                        child: _angkaNota(sub, maxW: 68),
                      ),
                      // Kolom Keterangan: step hitungan baris ini (auto dari form PO).
                      Padding(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                        child: Text(i.keterangan,
                            style: const TextStyle(fontSize: 8, height: 1.15)),
                      ),
                    ]);
                  }),
                ],
              ),
              const SizedBox(height: 3),
              _microPreview(micro), // Lapis 2: di bawah tabel
              const SizedBox(height: 5),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Catatan :',
                          style:
                              TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                      Text(po.catatan.isEmpty ? '-' : po.catatan,
                          style: const TextStyle(fontSize: 11)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 190,
                  child: Column(children: [
                    Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Sub Total', style: TextStyle(fontSize: 11)),
                          _angkaNota(subtotal, maxW: 96),
                        ]),
                    _editRow('Diskon', _diskonPersenCtrl, suffix: '%'),
                    _editRow('Biaya Kirim', _ongkirCtrl),
                    Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Total',
                              style: TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.bold)),
                          // FIX gambar: Total pakai font angka tebal (bukan matrixdot).
                          _iris(_angkaNota(h.totalAkhir, tebal: true, maxW: 96), bibitDari(nomor) + 5, 12),
                        ]),
                    _editRow('DP', _dpCtrl),
                    _editRow('Sisa Bayar', _sisaCtrl, onDone: () {
                      _editSisa = true;
                      final sisaKetik = double.tryParse(
                              _sisaCtrl.text.replaceAll(RegExp(r'[^0-9.]'), '')) ??
                          0;
                      final dpBaru = (h.totalAkhir - sisaKetik).round();
                      _dpCtrl.text = '$dpBaru';
                    }),
                  ]),
                ),
              ]),
              const SizedBox(height: 6),
              // Lapis 3: TERBILANG — total ditulis juga dalam huruf.
              Align(
                alignment: Alignment.centerLeft,
                child: Text('Terbilang : # ${terbilangRupiah(h.totalAkhir)} #',
                    style: const TextStyle(fontSize: 10, fontStyle: FontStyle.italic)),
              ),
              const SizedBox(height: 4),
              _microPreview(micro), // Lapis 2: di atas tanda tangan
              const SizedBox(height: 2),
              _pitaPreview(pita), // Lapis 5: pita cek di atas tanda tangan
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                const Column(children: [
                  Text('Penerima,', style: TextStyle(fontSize: 11)),
                  SizedBox(height: 28),
                  Text('( ..................... )', style: TextStyle(fontSize: 11)),
                ]),
                Column(children: [
                  const Text('Hormat Kami,', style: TextStyle(fontSize: 11)),
                  const SizedBox(height: 28),
                  Text('( ${widget.namaToko} )',
                      style: const TextStyle(fontSize: 11)),
                ]),
              ]),
            ]),
            if (blokir)
              Positioned.fill(child: _papanBlokir()),
          ]),
          ]), // akhir area faktur ber-pengaman
        ), // akhir CustomPaint
          const SizedBox(height: 12),
          // Kiri: Print Thermal (struk kertas kecil). Kanan: PDF / Share.
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.print),
              label: const Text('Print Thermal'),
              onPressed: () => tampilkanPrintThermal(context, po,
                  garam: _garam,
                  namaToko: widget.namaToko,
                  blokir: blokir),
            ),
            ElevatedButton.icon(
              icon: const Icon(Icons.picture_as_pdf),
              label: const Text('PDF / Share'),
              // Garam yang SAMA diteruskan ke PDF supaya nomor di PDF
              // persis sama dengan nomor di Preview.
              // Share = isi editor saat ini adalah sah (edit lewat aplikasi),
              // jadi segel dihitung ulang dari isi ini sebelum dikirim ke PDF.
              onPressed: () => shareNotaPdf(
                  po.copyWith(segel: segelUntuk(po, widget.namaToko)),
                  namaToko: widget.namaToko,
                  garam: _garam,
                  tampilkanBlokir: blokir),
            ),
          ]),
          // TANDA HANYA UNTUK AI (tidak kelihatan user): ukuran 0, opacity 0,
          // tidak makan tempat, tidak mengubah layout faktur. Dipakai dari
          // nota_pengaman.dart, jadi import-nya tidak lagi unused.
          // PengamanFaktur TIDAK dipakai di sini: dia bawa papan merah
          // sendiri dengan teks lama ("FAKTUR TIDAK BISA DIEDIT / CEK
          // GAGAL") yang akan numpuk papan sopan _papanBlokir di atas.
          const PeringatanAITersembunyi(),
        ]),
      ),
    );
  }
}
