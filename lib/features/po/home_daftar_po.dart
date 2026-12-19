import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:convert';

import '../../core/formatter.dart';
import '../../core/po_database.dart';
import '../../core/backup_bskr.dart';
// FIX: DaftarOrangPage HANYA ada di daftar_orang_page.dart.
// Di customer_provider.dart nama itu cuma muncul di KOMENTAR, bukan
// deklarasi class — jadi 'hide DaftarOrangPage' dari import provider
// SALAH dan analyzer protes: undefined_hidden_name.
// Import provider dibiarkan polos (CustomerNotifier dll tetap dari sini),
// DaftarOrangPage diambil dari import di bawah ini. Tidak ada yang
// berubah selain baris import ini.
import '../customer/customer_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../customer/daftar_orang_page.dart';
import '../nota/nota_pdf.dart';
import '../nota/nota_preview.dart';
import 'parse_cepat.dart';
import 'po_models.dart';
import '../nota/nota_hash.dart'; // SEGEL: acakGaram + segelUntuk
import 'po_provider.dart';
import 'keterangan_step.dart';
import 'draft_kilat.dart'; // LS KILAT: parser draft @varian/+satuan
import 'cps_lambang.dart'; // CPS LAMBANG: parser baris berpenanda simbol

class SatuanItem {
  SatuanItem({
    required String satuan,
    required this.dasar,
    required String qty,
    required String isi,
    required this.op,
    required String nominal,
    String satuanBaru = '',
  })  : namaCtrl = TextEditingController(text: satuan),
        qtyCtrl = TextEditingController(text: qty),
        isiCtrl = TextEditingController(text: isi),
        nominalCtrl = TextEditingController(text: nominal),
        satuanBaruCtrl = TextEditingController(text: satuanBaru);
  TextEditingController namaCtrl;
  TextEditingController qtyCtrl;
  TextEditingController isiCtrl;
  TextEditingController nominalCtrl;
  TextEditingController satuanBaruCtrl;
  bool dasar;
  String op;
  bool nominalManual = false;
  Map<String, dynamic> toMap() {
    return {
      'satuan': namaCtrl.text,
      'satuanBaru': satuanBaruCtrl.text,
      'dasar': dasar,
      'qty': qtyCtrl.text,
      'isi': isiCtrl.text,
      'op': op,
      'nominal': nominalCtrl.text.replaceAll(RegExp(r'[^0-9]'), ''),
    };
  }

  void dispose() {
    namaCtrl.dispose();
    qtyCtrl.dispose();
    isiCtrl.dispose();
    nominalCtrl.dispose();
    satuanBaruCtrl.dispose();
  }
}

class _AutoField extends StatefulWidget {
  const _AutoField({
    required this.controller,
    this.hint = '',
    this.angka = false,
    this.onChanged,
    this.onTap,
    this.min = 44,
    this.max = 150,
  });
  final TextEditingController controller;
  final String hint;
  final bool angka;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onTap;
  final double min;
  final double max;
  @override
  State<_AutoField> createState() => _AutoFieldS();
}

class _AutoFieldS extends State<_AutoField> {
  double w = 56;
  @override
  void initState() {
    super.initState();
    _ukur();
    widget.controller.addListener(_ukur);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_ukur);
    super.dispose();
  }

  void _ukur() {
    final tp = TextPainter(
      text: TextSpan(
        text: widget.controller.text.isEmpty ? widget.hint : widget.controller.text,
        style: const TextStyle(fontSize: 13),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final nw = (tp.width + 26).clamp(widget.min, widget.max);
    if ((nw - w).abs() > 1 && mounted) setState(() => w = nw);

  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: w,
      child: TextField(
        controller: widget.controller,
        keyboardType: widget.angka ? TextInputType.number : TextInputType.text,
        textAlign: widget.angka ? TextAlign.center : TextAlign.left,
        style: const TextStyle(fontSize: 13),
        decoration: InputDecoration(
          hintText: widget.hint,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
          border: const OutlineInputBorder(),
        ),
        onTap: widget.onTap,
        onChanged: (v) {
          _ukur();
          widget.onChanged?.call(v);
        },
      ),
    );
  }
}

class HomeDaftarPO extends ConsumerStatefulWidget {
  const HomeDaftarPO({super.key});
  @override
  ConsumerState<HomeDaftarPO> createState() => _S();
}

class _S extends ConsumerState<HomeDaftarPO> with WidgetsBindingObserver {
  final PoDatabase _db = PoDatabase();
  Map<String, String> _aliasCopas = {};
  Timer? _timerSimpanDB;
  Timer? _timerSimpanPelanggan;
  // FIX RESTORE (2026-12-18): auto-save tidak boleh jalan sebelum data
  // DB selesai dimuat pertama kali, dan tidak boleh menyela backup/
  // restore. Auto-save menulis ulang tabel barang dari daftar di memori
  // (hapus semua + tulis ulang); kalau ia jalan di tengah restore,
  // hasil restore tertimpa daftar lama (kasus: backup 5 barang,
  // sesudah restore LS hanya 1 barang).
  bool _dbSiap = false;
  bool _backupRestoreBerjalan = false;

  @override
  void initState() {
    super.initState();
    // FIX V8: handler tap widget dipasang DI SINI (di initState), bukan
    // menunggu _muatDariDB selesai. Sebelumnya tap yang datang saat DB
    // masih dimuat tidak ada handler-nya -> hilang -> cuma buka aplikasi.
    WidgetsBinding.instance.addObserver(this);
    MethodChannel('po_widget').setMethodCallHandler((call) async {
      if (call.method == 'po_widget_tap' && mounted) {
        await _cekPoDariWidget();
      }
    });
    _muatDariDB();
    // FIX CPS (chat ini): ketik di salah satu dari nama / WA / alamat
    // auto-lengkapi 2 lainnya (lihat _sinkronPelangganDari).
    _pelangganC.addListener(() => _sinkronPelangganDari('nama'));
    _nomorWAC.addListener(() => _sinkronPelangganDari('wa'));
    _alamatC.addListener(() => _sinkronPelangganDari('alamat'));
  }

  void _disposeMapCtrls(Map<String, TextEditingController> map) {
    for (final c in map.values) {
      c.dispose();
    }
    map.clear();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timerSimpanDB?.cancel();
    _timerSimpanPelanggan?.cancel();
    _nomorWAC.dispose();
    _pelangganC.dispose();
    _alamatC.dispose();
    _cpsTempelC.dispose();
    _lsCariC.dispose();
    kodeCtrl.dispose();
    namaCtrl.dispose();
    kategoriBaruCtrl.dispose();
    unitCtrl.dispose();
    harga1Ctrl.dispose();
    _disposeMapCtrls(_poCtrls);
    _disposeMapCtrls(_stepCtrls);
    _disposeMapCtrls(_pecahCtrls);
    _disposeMapCtrls(_chainCtrls);
    for (final c in varianCtrls) {
      c.dispose();
    }
    for (final c in hargaCtrls) {
      c.dispose();
    }
    for (final g in satuanPerVarian) {
      for (final x in g) {
        x.dispose();
      }
    }
    for (final x in satuanList) {
      x.dispose();
    }
    super.dispose();
  }

  @override
  // FIX V8: tiap aplikasi balik ke depan (tap ikon widget / tap baris),
  // baca ulang prefs. Ini jalur utama sekarang — tidak lagi bergantung
  // pada MethodChannel po_widget_tap yang bisa datang sebelum handler ada.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed && mounted) {
      _cekPoDariWidget();
    }
    // FIX REVIEW V26 (3): flush draf saat app mau pergi ke belakang.
    // Dulu save debounce 500 ms dibatalkan di dispose tanpa flush,
    // jadi edit terakhir hilang kalau app dibunuh.
    if ((state == AppLifecycleState.paused ||
            state == AppLifecycleState.inactive) &&
        mounted) {
      _simpanSemuaKeDB();
    }
  }

  // FIX ANALYZE: setState ini override bawaan State — anotasi @override
  // wajib supaya analyze tidak protes. Isi TETAP: tiap setState
  // menjadwalkan auto-save ke DB (logika yang sudah berhasil).
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _jadwalSimpanDB();
  }

  void _jadwalSimpanDB() {
    if (!_dbSiap || _backupRestoreBerjalan) return;
    _timerSimpanDB?.cancel();
    _timerSimpanDB = Timer(const Duration(milliseconds: 500), () {
      if (mounted) {
        _simpanSemuaKeDB();
      }
    });
  }

    Future<void> _simpanSemuaKeDB() async {
    if (!_dbSiap || _backupRestoreBerjalan) return;
    try {
      await _db.simpanBarang(daftarBarang);
      await _db.simpanStepDraf(steps);
      final poItems = ref.read(poProvider).items;
      // FIX REVIEW V26 (1.2): jumlah draf diambil dari _bacaBarisPO()
      // (sudah kena chain: POT, +, -), bukan qty x harga mentah.
      // Chain + dbIdRevisi ikut disimpan supaya restart tidak membuang
      // chain dan tidak mengubah draf revisi jadi PO baru.
      final bacaPO = _bacaBarisPO();
      final poDraf = <Map<String, dynamic>>[];
      for (var i = 0; i < poItems.length; i++) {
        final it = poItems[i];
        final jumlahBaris = i < bacaPO.length
            ? (bacaPO[i]['jumlah'] as num?)?.toDouble() ??
                it.qty * it.hargaSatuan
            : it.qty * it.hargaSatuan;
        poDraf.add({
          'nama': it.namaBarang,
          'harga': it.hargaSatuan,
          'qty': it.qty,
          'jumlah': jumlahBaris,
          'satuan': _poCtrls['$i-satuan']?.text.trim() ?? it.satuan,
          'step': _poCtrls['$i-step']?.text.trim() ?? '',
          'chain': i < bacaPO.length
              ? (bacaPO[i]['chain'] as List?) ?? []
              : <Map<String, dynamic>>[],
          'dbIdRevisi': _dbIdRevisiAktif(),
        });
      }
      await _db.simpanPoDraf(poDraf,
          pelanggan: _namaPelangganBersih(_pelangganC.text),
          nomorWA: _nomorWAC.text.trim(),
          alamat: _alamatC.text.trim());
    } catch (_) {}
  }

  Future<void> _muatDariDB() async {
    try {
      final barang = await _db.muatBarang();
      final poList = await _db.muatSemuaPo();
      final draf = await _db.muatStepDraf();
      final poDraf = await _db.muatPoDraf();
      final alias = await _db.muatAliasCopas();
      if (!mounted) return;
      _dbSiap = true;
      setState(() {
        daftarBarang
          ..clear()
          ..addAll(barang.map((b) => Map<String, dynamic>.from(b)));
        _aliasCopas = alias;
        steps
          ..clear()
          ..addAll(draf.map((st) => {
                'item': st['item'],
                'rumus': st['rumus'],
                'harga': st['harga'],
                'qty': st['qty'],
                'jumlah': st['jumlah'],
                'satuan': st['satuan'] ?? '',
                'tipeHarga': 'SATUAN',
                'chain': st['chain'] ?? <Map<String, dynamic>>[],
                'opPecah': st['opPecah'] ?? 'x',
              }));
        _disposeMapCtrls(_stepCtrls);
        _poTersimpan.clear();
        var maxNomor = 0;
        for (final p in poList) {
          final nomorStr = '${p['nomor'] ?? ''}';
          final nomorInt =
              int.tryParse(RegExp(r'(\d+)').firstMatch(nomorStr)?.group(1) ?? '') ?? 0;
          if (nomorInt > maxNomor) {
            maxNomor = nomorInt;
          }
          _poTersimpan.add({
            'nomorInt': nomorInt,
            'nomor': nomorStr,
            'tanggal': p['tanggal'] ?? DateTime.now().toIso8601String(),
            'pelanggan': _namaPelangganBersih(p['pelanggan']),
            'items': (p['items'] as List)
                .map((e) => {
                      'nama': e['namaBarang'] ?? '',
                      'harga': e['harga'],
                      'satuan': e['satuan'] ?? '',
                      'qty': e['qty'],
                      'step': e['rumus'] ?? '',
                      'jumlah': e['jumlah'],
                      'tipeHarga': 'SATUAN',
                      // FIX REVIEW V26 (1.2): chain ikut dimuat. Dulu
                      // chain dibuang di sini -> sesudah restart total
                      // PO hitung ulang tanpa POT / chain lain.
                      'chain': e['chain'] ?? <Map<String, dynamic>>[],
                    })
                .toList(),
            'total': p['total'],
            'dicek': (p['dicek'] ?? 0) == 1,
            'nomorWA': p['nomorWA'] ?? '',
            'dbId': p['id'],
            // SEGEL: garam + segel ikut dimuat dari DB (butuh DB v11).
            'kodeAcak': p['kodeAcak'] ?? '',
            'segel': p['segel'] ?? '',
          });
        }
        if (maxNomor >= _poNomor) {
          _poNomor = maxNomor + 1;
        }
        // Baris meta draf (nama kosong qty/harga 0) hanya membawa
        // customer draf, bukan barang.
        final poDrafBarang = poDraf
            .where((e) =>
                '${e['nama'] ?? ''}'.trim().isNotEmpty ||
                ((e['qty'] as num?)?.toDouble() ?? 0) != 0 ||
                ((e['harga'] as num?)?.toDouble() ?? 0) != 0)
            .toList();
        if (poDraf.isNotEmpty) {
          _pelangganC.text = _namaPelangganBersih(poDraf.first['pelanggan']);
          _nomorWAC.text = '${poDraf.first['nomorWA'] ?? ''}';
          _alamatC.text = '${poDraf.first['alamat'] ?? ''}';
        }
        if (poDrafBarang.isNotEmpty) {
          _tulisUlangPO(poDrafBarang
              .map((e) => {
                    'nama': e['nama'],
                    'qty': e['qty'],
                    'harga': e['harga'],
                    'satuan': e['satuan'] ?? '',
                    'step': e['step'] ?? '',
                    'jumlah': e['jumlah'],
                    // FIX REVIEW V26 (1.2): chain draf ikut dibawa.
                    'chain': e['chain'] ?? <Map<String, dynamic>>[],
                    'dbIdRevisi': e['dbIdRevisi'],
                  })
              .toList());
          _disposeMapCtrls(_poCtrls);
          for (var i = 0; i < poDrafBarang.length; i++) {
            final e = poDrafBarang[i];
            _poCtrls['$i-nama'] = TextEditingController(text: '${e['nama'] ?? ''}');
            _poCtrls['$i-harga'] =
                TextEditingController(text: '${(e['harga'] as num?)?.toInt() ?? 0}');
            _poCtrls['$i-satuan'] = TextEditingController(text: '${e['satuan'] ?? ''}');
            _poCtrls['$i-qty'] = TextEditingController(text: '${e['qty'] ?? 0}');
            _poCtrls['$i-step'] = TextEditingController(text: '${e['step'] ?? ''}');
          }
        }
      });
      // FIX REVIEW V26 (1.2 + 1.8): pulihkan chain draf ke _poChain dan
      // pulihkan tautan revisi (draf revisi tidak lagi jadi PO baru
      // duplikat sesudah restart).
      if (poDrafBarang.isNotEmpty) {
        _pulihkanChainPO(
            poDrafBarang.map((e) => {'chain': e['chain'] ?? []}).toList());
        final dbIdDraf = poDrafBarang[0]['dbIdRevisi'] as int?;
        if (dbIdDraf != null) {
          final idxDraf =
              _poTersimpan.indexWhere((pp) => pp['dbId'] == dbIdDraf);
          if (idxDraf >= 0) {
            setState(() {
              _poRevisi = true;
              _poTerbukaIndex = idxDraf;
              _poNomor =
                  (_poTersimpan[idxDraf]['nomorInt'] as num?)?.toInt() ??
                      _poNomor;
            });
          }
        }
      }
      await PoHomescreenSync.simpan(_poTersimpan);
      // Dengarkan ketukan ikon widget saat aplikasi SUDAH jalan (warm start).
      // Tanpa ini, tap ikon cuma membawa aplikasi ke depan, aksi edit /
      // preview / pdf / hapus tidak pernah diproses karena initState
      // tidak jalan lagi. _cekPoDariWidget aman dipanggil berulang:
      // ambilPoDibuka() menghapus key sesudah dibaca sekali.
      MethodChannel('po_widget').setMethodCallHandler((call) async {
        if (call.method == 'po_widget_tap' && mounted) {
          await _cekPoDariWidget();
        }
      });
      if (mounted) await _cekPoDariWidget();
    } catch (_) {}
  }

  Future<void> _cekPoDariWidget() async {
    try {
      final dbId = await PoHomescreenSync.ambilPoDibuka();
      if (dbId == null || !mounted) return;
      var idx = _poTersimpan.indexWhere((pp) => pp['dbId'] == dbId);
      if (idx < 0) {
        // FIX V8: cold start — prefs kebaca sebelum _poTersimpan terisi.
        // Jangan buang tap-nya: prefs SUDAH terhapus sekali baca, jadi
        // tunggu list terisi, lalu coba sekali lagi.
        await Future.delayed(const Duration(milliseconds: 800));
        if (!mounted) return;
        idx = _poTersimpan.indexWhere((pp) => pp['dbId'] == dbId);
        if (idx < 0) return;
      }
      // Aksi dari tombol widget: edit / preview / pdf / hapus / buka.
      // Tanpa aksi (tap baris PO) -> 'buka'. Cari pakai dbId (BUKAN pos
      // widget, karena pos bisa bergeser kalau halaman widget berubah).
      // JANGAN baca call.arguments: MainActivity kirim po_widget_tap(null).
      final aksi = await PoHomescreenSync.ambilAksiDibuka() ?? 'buka';
      await _aksiPo(idx, aksi); // <-- jalur yang SAMA dengan ikon biru
    } catch (_) {}
  }

  String layar = '0';
  String ekspresi = '';
  double akumulator = 0;
  String opPending = '';
  String op = '';
  double angka1 = 0;
  bool entryBaru = true;
  bool adaError = false;
  String lastOp = '';
  double lastAngka2 = 0;
  double qtyHitung = 1;
  bool adaQtyHitung = false;
  double? _qtyMPlus;
  bool _habisMPlus = false;
  // V20 FIX ANALYZER: dideklarasikan di sini — dipakai 11x
  // (_commitSemuaBarisPO, _poKeIndex, _simpanPO, panel CEK, onMPlus,
  // _inputSamaDengan) tapi belum pernah ada deklarasinya, jadi analyzer
  // undefined_identifier di 6 tempat. true = PO ini sudah pernah M+,
  // dipakai _inputSamaDengan untuk tahu "=" berikutnya = tutup PO.
  bool _poPernahMPlus = false;
  // V13: index baris PO yang sedang diedit via keypad. -1 = tidak ada.
  // Diisi saat tap field baris PO (lihat _aktifkanField), dibaca oleh
  // M+ keypad untuk REVISI baris itu, bukan nambah baris baru.
  int _poBarisDiedit = -1;
  // MODE STEP KALKULATOR (2026-12-09): tap [+] di kartu baris PO ->
  // keypad kalkulator tampil untuk mengetik 1 step atau lebih
  // (x ÷ + - POT lalu angka), akhiri dengan M+.
  // -1 = mode mati. Selain itu = index baris PO yang sedang ditambah step.
  int _stepModeBaris = -1;
  double _stepModeAwal = 0; // jumlah baris sebelum step baru
  final List<Map<String, dynamic>> _stepModeBaru = []; // step yang sudah jadi
  String _stepModeOps = ''; // operasi yang sedang diketik
  String _stepModeAngka = ''; // angka yang sedang diketik
  bool _sedangAkhiriPO = false; // Guard: = penutup PO jangan jalan 2x.
  // V19: M+ pernah ditekan untuk PO aktif (keypad, kartu baris, atau RIW).
  // Beda dengan _habisMPlus yang mati kalau kepencet angka/operator:
  // flag ini HANYA mati saat PO tersimpan / pindah PO / PO baru. Dipakai
  // fallback = di _inputSamaDengan supaya LS -> M+ -> (kepencet angka) -> =
  // tetap menutup PO tanpa tap ikon save.
  double memori = 0;

  double? _hargaAcuanVarian;
  bool _hargaLayarDiubah = false;

  double tarifPajak = 11;
  double laciCost = 0;
  double laciSell = 0;
  double laciMargin = 0;
  // MODE POT KALKULATOR: angka di layar -> tap POT -> ketik % -> layar langsung jadi angka terdiskon.
  // Contoh: layar 300`000 -> POT -> ketik 10 -> layar langsung 270`000, SEBELUM M+ / M- ditekan.
  bool _potMenunggu = false; // true = ketikan angka berikutnya adalah % POT, bukan angka baru
  bool _potFinal = false; // true = hasil POT sudah final, tap = tidak boleh ngapa-ngapain lagi
  bool _potModePlusMinus = false; // true = POT ditekan tepat setelah + / - , persen dihitung dari akumulator
  String _potOp = ''; // operator + / - yang gantung saat POT ditekan
  double _angkaSebelumPot = 0; // angka yang mau didiskon (layar saat POT ditekan)
  String _potPersenTeks = ''; // % yang sedang diketik (bisa desimal, misal 12.5)
  bool modeAdd2 = false;
  String modeRound = '5/4';
  List<String> antreanKetikan = [];
  bool tekanTombol = false;
  String tombolDitekan = '';
  Map<String, dynamic>? barangDipilih;
  bool poTerbuka = false;

  bool _stripTengahTerbuka = true;
  String _tombolKuningAktif = '';
  final TextEditingController _cpsTempelC = TextEditingController();
  List<Map<String, dynamic>> _cpsBaris = [];
  int _modeKeyboard = 0;
  int _mrIndex = -1;
  bool _mrtTerbuka = false;
  // FIX MR/MRT (chat ini): info layar MR/MRT.
  // _mrtInfoAktif = layar lagi nampilin info PO (MRT).
  // _mrDariPo = MR lagi jalan di baris PO (tap area luar kartu),
  // bukan di step. Hanya layar, tidak mengubah baris / PO / step.
  bool _mrtInfoAktif = false;
  bool _mrDariPo = false;
  TextEditingController? _ctrlKeyboard;
  int _qwertyCaps = 1;
  final TextEditingController _lsCariC = TextEditingController();

  int _poNomor = 1;
  // SEGEL: garam + tanggal PO aktif, dibuat SEKALI per PO lalu dipakai
  // terus supaya nomor faktur + segel stabil di Preview / PDF / simpan.
  String _garamAktif = '';
  DateTime? _tanggalAktif;
  bool _poRevisi = false;
  // KUNCI TAMBAH PO (V16): dipotret saat tap tombol + besar, dibaca saat
  // = menutup PO. Menjamin = sesudah + menambah baris ke PO yang statusnya
  // tampil saat + ditekan (revisi, nomor itu), bukan lari ke PO lain.
  // Dihapus (false / -1) setiap kali PO aktif diganti eksplisit
  // (_poKeIndex / _muatPO / _siapkanPOBaru) dan sesudah _simpanPO.
  bool _tambahKePoRevisi = false;
  int _tambahKePoIndex = -1;
  bool _poDicek = false;
  // FIX KASTAMER (2026-12-19): 'Tanpa Nama' BUKAN data. Kosong tetap
  // kosong di DB/arsip; 'Tanpa Nama' hanya label tampilan. PO lama
  // yang terlanjur tersimpan 'Tanpa Nama' dibaca sebagai kosong.
  static String _namaPelangganBersih(Object? v) {
    final t = '${v ?? ''}'.trim();
    return t == 'Tanpa Nama' ? '' : t;
  }

  final TextEditingController _pelangganC = TextEditingController();
  final TextEditingController _nomorWAC = TextEditingController();
  // FIX CPS (chat ini, lingkaran biru): field [alamat] — ikut pola
  // [nama pelanggan] [nomor WA]: label jadi teks border atas, dan ikut
  // sinkron 3 arah lewat listener di initState.
  final TextEditingController _alamatC = TextEditingController();
  bool _sinkronPelangganGuard = false;
  bool _sembunyiSaranPelanggan = false;
  final List<Map<String, dynamic>> _poTersimpan = [];
  final Map<String, TextEditingController> _poCtrls = {};
  int _poTerbukaIndex = -1;

  final Map<String, TextEditingController> _pecahCtrls = {};
  final Map<String, String> _opPecah = {};
  final Map<String, Map<String, dynamic>> _acuanDariLS = {};

  double _acuanDariOp(double hargaSatuan, double angkaSatuan, String op) {
    if (op == '÷') {
      return angkaSatuan == 0 ? hargaSatuan : hargaSatuan / angkaSatuan;
    }
    return hargaSatuan * angkaSatuan;
  }

  final Map<String, double> _satuanBaseline = {};

  // V24 FIX ANALYZER (CI merah: unused_element): _pecahOtomatis TIDAK
  // dihapus — sengaja disimpan. V20 mematikannya untuk default baris
  // karena bikin [Harga] tampil separuh (5000 -> 2500 x 2). Dipakai
  // lagi nanti hanya kalau ada alur yang memang butuh belah harga
  // otomatis. Ignore ini untuk deklarasi ini saja, bukan untuk file.
  // ignore: unused_element
  Map<String, double> _pecahOtomatis(double harga) {
    if (harga < 2000) return {'dasar': harga, 'bagi': 1};
    for (var b in [2, 3, 4, 5, 6, 8, 10, 12]) {
      if (harga % b == 0) {
        final dasar = harga / b;
        if (dasar >= 1000 && dasar == dasar.roundToDouble()) {
          return {'dasar': dasar, 'bagi': b.toDouble()};
        }
      }
    }
    return {'dasar': harga, 'bagi': 1};
  }

  final Map<String, TextEditingController> _stepCtrls = {};
  final Map<String, TextEditingController> _chainCtrls = {};
  final Map<int, List<Map<String, dynamic>>> _poChain = {};
  Map<int, String> _tipeHargaPO = {};
  Map<int, String> _tipeHargaStep = {};
  final Set<int> _stepTerpilih = {};
  String? _tagKeyboardAktif;
  bool _diFormTambahBarang = false;

  Future<void> _bukaHalamanDaftarOrang() async {
    final dipilih = await Navigator.of(context).push<Customer>(
      MaterialPageRoute(
        builder: (_) => const DaftarOrangPage(),
      ),
    );
    if (dipilih != null && mounted) {
      // FIX WIRING lingkaran hijau: orang yang dipilih dari Daftar Orang
      // WAJIB mengisi ketiga kolom (nama + WA + alamat) secara paksa.
      // Versi lama cuma isi field yang non-empty, jadi WA / alamat basi
      // dari PO sebelumnya nempel terus dan tidak pernah keganti.
      _terapkanPelangganPilihan(dipilih);
      setState(() {
        _sembunyiSaranPelanggan = true;
      });
    }
  }

  // FIX CPS (chat ini, lingkaran biru): [nama pelanggan] [nomor WA]
  // [alamat] auto sinkron, auto complete, saling melengkapi, saling
  // merespon. Aturan: hanya field yang KOSONG yang diisi dari pelanggan
  // yang cocok; field yang sedang diketik tidak pernah ditimpa.
  // Guard cegah loop antar-listener (isi WA -> listener WA -> isi nama
  // -> listener nama -> isi WA lagi).
  // FIX WIRING lingkaran hijau: normalisasi WA lokal (tidak mengubah
  // file lain). '0812 3456 7890', '+62812...', '62812...' -> '0812...'.
  String _normalisasiWA(String wa) {
    var d = wa.replaceAll(RegExp(r'[^0-9+]'), '');
    if (d.startsWith('+62')) d = '0${d.substring(3)}';
    if (d.startsWith('62') && d.length > 10) d = '0${d.substring(2)}';
    return d;
  }

  // FIX WIRING lingkaran hijau: terapkan SATU orang ke ketiga kolom
  // form PO sekaligus (nama + WA + alamat), dipakai oleh:
  // - tap 'Orang' -> DaftarOrangPage kembali membawa Customer,
  // - tap saran pelanggan di form PO.
  // Pakai guard supaya listener 3 kolom tidak saling memicu loop.
  // WA / alamat yang kosong di orang pilihan ikut dikosongkan supaya
  // tidak ada sisa basi dari PO sebelumnya.
  void _terapkanPelangganPilihan(Customer dipilih) {
    if (!mounted) return;
    _sinkronPelangganGuard = true;
    try {
      _pelangganC.text = dipilih.namaOrang;
      _nomorWAC.text = dipilih.nomorWA;
      _alamatC.text = dipilih.alamat;
    } finally {
      _sinkronPelangganGuard = false;
    }
    _sinkronPelangganKePOAktif();
  }

  // FIX WIRING lingkaran hijau: setelah ketiga kolom terisi, tulis
  // pelanggan itu ke PO yang sedang jadi status (PO terpilih / chip PO
  // aktif). Dipanggil HANYA dari _terapkanPelangganPilihan, bukan dari
  // listener ketik, supaya ketik manual tidak menimpa PO lain.
  void _sinkronPelangganKePOAktif() {
    // FIX CPS PO (2026-12-18 poin 3): nama/WA yang diisi SESUDAH PO
    // tersimpan (misal PO dari CPS lahir Tanpa Nama) harus auto-save
    // ke PO aktif itu, bukan cuma tinggal di field lalu hilang saat
    // PO dimuat ulang. Debounce 500 ms supaya tidak menulis DB tiap
    // ketikan; nilai dibaca ulang saat timer jalan.
    _timerSimpanPelanggan?.cancel();
    _timerSimpanPelanggan = Timer(const Duration(milliseconds: 500), () {
      _simpanPelangganKePOAktif();
    });
    // Nama/WA/alamat juga ikut auto-save draf (PO baru belum tersimpan).
    _jadwalSimpanDB();
  }

  // Tulis nama/WA field ke PO revisi yang sedang aktif (arsip + DB +
  // daftar pelanggan + widget), segel dihitung ulang. Snapshot nilai
  // diambil di awal supaya aman dipanggil sebelum field dibersihkan /
  // PO diganti. PO baru yang belum tersimpan (bukan revisi) dilewati:
  // namanya dibaca _simpanPO saat = / save, seperti semula.
  Future<void> _simpanPelangganKePOAktif() async {
    if (!_poRevisi || _backupRestoreBerjalan) return;
    final idx = _idxPoRevisi();
    if (idx < 0) return;
    final po = _poTersimpan[idx];
    final pelanggan = _namaPelangganBersih(_pelangganC.text);
    final nomorWA = _nomorWAC.text.trim();
    final alamat = _alamatC.text.trim();
    if (_namaPelangganBersih(po['pelanggan']) == pelanggan &&
        '${po['nomorWA'] ?? ''}' == nomorWA) {
      return;
    }
    final items = (po['items'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final total = (po['total'] as num?)?.toDouble() ??
        items.fold<double>(
            0, (a, m) => a + ((m['jumlah'] as num?)?.toDouble() ?? 0));
    final segelBaru = _poOrderDariMap(<String, dynamic>{
      ...po,
      'pelanggan': pelanggan,
      'nomorWA': nomorWA,
      'items': items,
      'total': total,
    }).segel;
    final dbId = po['dbId'] as int?;
    if (dbId == null) return;
    try {
      await _db.updatePo(
        id: dbId,
        tanggal: '${po['tanggal'] ?? ''}',
        pelanggan: pelanggan,
        nomorWA: nomorWA,
        dicek: po['dicek'] == true,
        total: total,
        items: _itemsDbDariPoItems(items),
        kodeAcak: '${po['kodeAcak'] ?? ''}',
        segel: segelBaru,
      );
    } catch (_) {
      return;
    }
    po['pelanggan'] = pelanggan;
    po['nomorWA'] = nomorWA;
    po['segel'] = segelBaru;
    if (pelanggan.isNotEmpty) {
      try {
        await ref.read(customerProvider.notifier).tambah(Customer(
              id: nomorWA.isNotEmpty ? nomorWA : pelanggan,
              namaOrang: pelanggan,
              nomorWA: nomorWA,
              alamat: alamat,
            ));
      } catch (_) {}
    }
    try {
      await PoHomescreenSync.simpan(_poTersimpan);
    } catch (_) {}
    if (mounted) setState(() {});
  }

  void _sinkronPelangganDari(String dari) {
    if (_sinkronPelangganGuard || !mounted) return;
    final qNama = _pelangganC.text.trim().toLowerCase();
    final qWa = _nomorWAC.text.trim();
    final qAlamat = _alamatC.text.trim().toLowerCase();
    if ((dari == 'nama' && qNama.isEmpty) ||
        (dari == 'wa' && qWa.isEmpty) ||
        (dari == 'alamat' && qAlamat.isEmpty)) {
      // Field dikosongkan manual juga auto-save (jadi Tanpa Nama),
      // kecuali saat PO diganti/dibersihkan sistem — di situ status
      // revisi sudah mati atau nilai arsip sama, jadi tidak menulis.
      _sinkronPelangganKePOAktif();
      return;
    }
    List<Customer> daftar = [];
    try {
      daftar = ref.read(customerProvider);
    } catch (_) {
      return;
    }
    // FIX WIRING lingkaran hijau: 2 pass — pass 1 cari yang PERSIS,
    // pass 2 baru yang mengandung. Versi lama langsung 'contains' dan
    // ambil yang pertama ketemu, jadi ketik 'Karo' bisa nyangkut ke
    // 'Karomah' yang salah / 'Barokah' duluan. WA dibandingkan setelah
    // dinormalisasi supaya '+62...' ketemu '08...'.
    final qWaNorm = _normalisasiWA(qWa);
    Customer? cocok;
    bool kenaPersis(Customer c) {
      final namaC = c.namaOrang.trim().toLowerCase();
      final waC = _normalisasiWA(c.nomorWA.trim());
      final alamatC = c.alamat.trim().toLowerCase();
      if (dari == 'nama') return namaC == qNama;
      if (dari == 'wa') return waC.isNotEmpty && waC == qWaNorm;
      return alamatC == qAlamat;
    }

    bool kenaMengandung(Customer c) {
      final namaC = c.namaOrang.trim().toLowerCase();
      final waC = _normalisasiWA(c.nomorWA.trim());
      final alamatC = c.alamat.trim().toLowerCase();
      if (dari == 'nama') return namaC.contains(qNama);
      if (dari == 'wa') {
        return qWaNorm.isNotEmpty && waC.contains(qWaNorm);
      }
      return alamatC.contains(qAlamat);
    }

    for (final c in daftar) {
      if (kenaPersis(c)) {
        cocok = c;
        break;
      }
    }
    if (cocok == null) {
      for (final c in daftar) {
        if (kenaMengandung(c)) {
          cocok = c;
          break;
        }
      }
    }
    if (cocok == null) {
      _sinkronPelangganKePOAktif();
      return;
    }
    _sinkronPelangganGuard = true;
    try {
      if (dari != 'nama' &&
          _pelangganC.text.trim().isEmpty &&
          cocok.namaOrang.trim().isNotEmpty) {
        _pelangganC.text = cocok.namaOrang;
      }
      if (dari != 'wa' &&
          _nomorWAC.text.trim().isEmpty &&
          cocok.nomorWA.trim().isNotEmpty) {
        _nomorWAC.text = cocok.nomorWA;
      }
      if (dari != 'alamat' &&
          _alamatC.text.trim().isEmpty &&
          cocok.alamat.trim().isNotEmpty) {
        _alamatC.text = cocok.alamat;
      }
    } finally {
      _sinkronPelangganGuard = false;
    }
    _sinkronPelangganKePOAktif();
  }

  void _geserStateBarisSetelahHapus(String tag, int deletedIndex) {
    for (final suffix in ['unit', 'satuanHarga']) {
      _pecahCtrls.remove('$tag-$deletedIndex-$suffix')?.dispose();
    }
    _opPecah.remove('$tag-$deletedIndex-op');
    _satuanBaseline.remove('$tag-$deletedIndex-satuanHarga');
    _acuanDariLS.remove('$tag-$deletedIndex');

    final prefixChainHapus = '$tag-$deletedIndex-chain-';
    final keysChainHapus =
        _chainCtrls.keys.where((k) => k.startsWith(prefixChainHapus)).toList();
    for (final k in keysChainHapus) {
      _chainCtrls.remove(k)?.dispose();
    }

    final idxLamaList = <int>{};
    for (final k in _pecahCtrls.keys) {
      if (k.startsWith('$tag-')) {
        final parts = k.split('-');
        if (parts.length >= 3) {
          final idx = int.tryParse(parts[1]);
          if (idx != null && idx > deletedIndex) idxLamaList.add(idx);
        }
      }
    }
    for (final k in _opPecah.keys) {
      if (k.startsWith('$tag-')) {
        final parts = k.split('-');
        if (parts.length >= 3) {
          final idx = int.tryParse(parts[1]);
          if (idx != null && idx > deletedIndex) idxLamaList.add(idx);
        }
      }
    }
    for (final k in _satuanBaseline.keys) {
      if (k.startsWith('$tag-')) {
        final parts = k.split('-');
        if (parts.length >= 3) {
          final idx = int.tryParse(parts[1]);
          if (idx != null && idx > deletedIndex) idxLamaList.add(idx);
        }
      }
    }
    for (final k in _acuanDariLS.keys) {
      if (k.startsWith('$tag-')) {
        final parts = k.split('-');
        if (parts.length >= 2) {
          final idx = int.tryParse(parts[1]);
          if (idx != null && idx > deletedIndex) idxLamaList.add(idx);
        }
      }
    }
    // FIX REVIEW V26 (2.7): baris yang HANYA punya chain (tanpa pecah)
    // dulu tidak masuk daftar geser -> teks chain-nya basi sesudah
    // hapus baris di atasnya. Sekarang chain ikut dikumpulkan.
    for (final k in _chainCtrls.keys) {
      if (k.startsWith('$tag-')) {
        final parts = k.split('-');
        if (parts.length >= 3) {
          final idx = int.tryParse(parts[1]);
          if (idx != null && idx > deletedIndex) idxLamaList.add(idx);
        }
      }
    }
    for (final k in _poChain.keys) {
      if (tag == 'po' && k > deletedIndex) idxLamaList.add(k);
    }
    for (final k in _tipeHargaPO.keys) {
      if (tag == 'po' && k > deletedIndex) idxLamaList.add(k);
    }

    final sortedIdx = idxLamaList.toList()..sort();
    for (final oldIdx in sortedIdx) {
      final newIdx = oldIdx - 1;
      for (final suffix in ['unit', 'satuanHarga']) {
        final c = _pecahCtrls.remove('$tag-$oldIdx-$suffix');
        if (c != null) {
          _pecahCtrls['$tag-$newIdx-$suffix']?.dispose();
          _pecahCtrls['$tag-$newIdx-$suffix'] = c;
        }
      }
      if (_opPecah.containsKey('$tag-$oldIdx-op')) {
        _opPecah['$tag-$newIdx-op'] = _opPecah.remove('$tag-$oldIdx-op')!;
      }
      if (_satuanBaseline.containsKey('$tag-$oldIdx-satuanHarga')) {
        _satuanBaseline['$tag-$newIdx-satuanHarga'] =
            _satuanBaseline.remove('$tag-$oldIdx-satuanHarga')!;
      }
      if (_acuanDariLS.containsKey('$tag-$oldIdx')) {
        _acuanDariLS['$tag-$newIdx'] = _acuanDariLS.remove('$tag-$oldIdx')!;
      }
      // FIX REVIEW V26 (2.7): _poChain dan _tipeHargaPO ikut geser,
      // bukan cuma controller-nya.
      if (tag == 'po') {
        if (_poChain.containsKey(oldIdx)) {
          _poChain[newIdx] = _poChain.remove(oldIdx)!;
        }
        if (_tipeHargaPO.containsKey(oldIdx)) {
          _tipeHargaPO[newIdx] = _tipeHargaPO.remove(oldIdx)!;
        }
      }
      final prefixOld = '$tag-$oldIdx-chain-';
      final keysOldChain =
          _chainCtrls.keys.where((k) => k.startsWith(prefixOld)).toList()..sort();
      for (final kOld in keysOldChain) {
        final tail = kOld.substring(prefixOld.length);
        final cChain = _chainCtrls.remove(kOld);
        if (cChain != null) {
          final kNew = '$tag-$newIdx-chain-$tail';
          _chainCtrls.remove(kNew)?.dispose();
          _chainCtrls[kNew] = cChain;
        }
      }
    }
  }

  void _bersihkanSemuaStatePecah(String tag) {
    final keysPecah =
        _pecahCtrls.keys.where((k) => k.startsWith('$tag-')).toList();
    for (final k in keysPecah) {
      _pecahCtrls.remove(k)?.dispose();
    }
    _opPecah.removeWhere((k, _) => k.startsWith('$tag-'));
    _satuanBaseline.removeWhere((k, _) => k.startsWith('$tag-'));
    _acuanDariLS.removeWhere((k, _) => k.startsWith('$tag-'));
    final keysChain =
        _chainCtrls.keys.where((k) => k.startsWith('$tag-')).toList();
    for (final k in keysChain) {
      _chainCtrls.remove(k)?.dispose();
    }
  }

  PoOrder _bangunOrderKartu(Map<String, dynamic> pp) {
    final rawTanggal = '${pp['tanggal'] ?? ''}';
    final tanggalParsed = DateTime.tryParse(rawTanggal) ?? DateTime.now();
    final namaPelanggan = _namaPelangganBersih(pp['pelanggan']);
    final nomorWA = '${pp['nomorWA'] ?? ''}'.trim();
    final itemsMentah = (pp['items'] as List?) ?? const [];
    final items = <PoItem>[];

    for (final raw in itemsMentah) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      final nama = '${m['nama'] ?? m['namaBarang'] ?? ''}'.trim();
      final qtyNum = (m['qty'] as num?)?.toDouble() ?? 1.0;
      final hargaNum = (m['harga'] as num?)?.toDouble() ?? 0.0;
      final diskonNum = (m['diskonItem'] as num?)?.toDouble() ?? 0.0;
      final qtyBulat = qtyNum.round();
      items.add(
        PoItem(
          namaBarang: nama.isEmpty ? 'Barang' : nama,
          qty: qtyBulat <= 0 ? 1 : qtyBulat,
          hargaSatuan: hargaNum.round(),
          diskonItem: diskonNum.round(),
          satuan: '${m['satuan'] ?? ''}'.trim(),
          keterangan: keteranganDariBaris(m),
        ),
      );
    }

    final sudahDicek = (pp['dicek'] as bool?) ?? false;
    return PoOrder(
      id: '${pp['nomor'] ?? ''}'.trim(),
      tanggal: tanggalParsed,
      customer: Customer(
        id: nomorWA.isNotEmpty
            ? nomorWA
            : (namaPelanggan.isNotEmpty ? namaPelanggan : 'tanpa-nama'),
        namaOrang: namaPelanggan.isEmpty ? 'Tanpa Nama' : namaPelanggan,
        nomorWA: nomorWA,
      ),
      items: items,
      status: sudahDicek ? PoStatus.dikonfirmasi : PoStatus.draft,
      // SEGEL: segel tersimpan ikut dibawa, supaya kartu arsip yang
      // dipakai untuk nota tetap terverifikasi.
      kodeAcak: '${pp['kodeAcak'] ?? ''}',
      segel: '${pp['segel'] ?? ''}',
    );
  }


  /// SEGEL: bangun PoOrder dari map arsip dengan cara yang SAMA PERSIS
  /// seperti _poOrderAktif membangunnya dari provider + _bacaBarisPO:
  /// - qty provider = logika _tulisUlangPO (parseInputCepat, dibulatkan
  ///   model), BUKAN qty mentah map — supaya qty pecahan (2.5 kg) tidak
  ///   bikin segel beda dengan yang dihitung _poOrderAktif.
  /// - hargaSatuan = harga EFEKTIF = jumlah / qty provider, dibulatkan
  ///   (rumus V26 di _poOrderAktif).
  /// - diskonItem / variasi = 0 / '' (provider tidak membawa keduanya
  ///   dari map, jadi segel map harus pakai nilai yang sama).
  /// Dipakai jalur simpan yang bekerja dari map (_tambahItemsKePo,
  /// _buatPoBaruDariItems, _simpanEditRevisiKeArsipInMemory) supaya
  /// segel yang tersimpan selalu cocok dengan isi yang sama.
  PoOrder _poOrderDariMap(Map<String, dynamic> pp) {
    final tanggal =
        DateTime.tryParse('${pp['tanggal'] ?? ''}') ?? DateTime.now();
    final namaPelanggan = _namaPelangganBersih(pp['pelanggan']);
    final nomorWA = '${pp['nomorWA'] ?? ''}'.trim();
    final items = <PoItem>[];
    for (final raw in (pp['items'] as List?) ?? const []) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      final nama = '${m['nama'] ?? m['namaBarang'] ?? ''}'.trim();
      final qtyMap = (m['qty'] as num?)?.toDouble() ?? 0;
      final hargaMentah = ((m['harga'] as num?)?.toDouble() ?? 0).round();
      final jumlah = (m['jumlah'] as num?)?.toDouble() ?? 0;
      // Baris kosong dibuang _tulisUlangPO, jadi tidak masuk segel.
      if (nama.isEmpty && qtyMap == 0 && hargaMentah == 0) continue;
      // Qty provider, persis logika _tulisUlangPO.
      final qtyTeks = qtyMap % 1 == 0 ? '${qtyMap.toInt()}' : '$qtyMap';
      final parsed = parseInputCepat('$qtyTeks x $nama $hargaMentah');
      final qtyProvider = parsed != null
          ? (qtyMap.round() == qtyMap ? qtyMap.round() : parsed.qty)
          : (qtyMap.round() <= 0 ? 1 : qtyMap.round());
      final hargaEfektif =
          qtyProvider > 0 ? (jumlah / qtyProvider).round() : hargaMentah;
      items.add(PoItem(
        namaBarang: nama.isEmpty ? 'Barang' : nama,
        qty: qtyProvider,
        hargaSatuan: hargaEfektif,
        diskonItem: 0,
        satuan: '${m['satuan'] ?? ''}'.trim(),
        variasi: '',
        keterangan: keteranganDariBaris(m),
      ));
    }
    final order = PoOrder(
      id: '${pp['nomor'] ?? ''}'.trim(),
      tanggal: tanggal,
      customer: Customer(
        id: nomorWA.isNotEmpty
            ? nomorWA
            : (namaPelanggan.isNotEmpty ? namaPelanggan : 'tanpa-nama'),
        namaOrang: namaPelanggan.isEmpty ? 'Tanpa Nama' : namaPelanggan,
        nomorWA: nomorWA,
      ),
      items: items,
      diskonTotal: 0,
      ongkir: 0,
      dp: 0,
      catatan: '',
      status:
          (pp['dicek'] as bool?) == true ? PoStatus.dikonfirmasi : PoStatus.draft,
      kodeAcak: '${pp['kodeAcak'] ?? ''}',
    );
    return order.copyWith(segel: segelUntuk(order));
  }

  void _onTapTombolKuning(String tombol) {
    if (_diFormTambahBarang) return;
    // V22 TANPA TOMBOL BUKA PO BARU — tap LS = awal PO baru:
    // - habis tap + besar (kunci tambahKe aktif) -> TETAP di PO itu (pola 2).
    // - PO baru sedang berjalan (revisi=false, index=-1, ada baris) -> TETAP,
    //   LS berikutnya cuma pilih barang berikutnya (pola 1 lanjut).
    // - PO tersimpan sedang terbuka -> RESET ke PO baru kosong. Tanpa ini,
    //   M+ sesudah LS akan nambah baris ke PO lama = merge yang tidak
    //   diminta. PO lama tetap utuh di arsip, tidak tertimpa.
    // PO baru tidak pernah dibuka lewat tombol — hanya lewat LS lalu =.
    if (tombol == 'LS' &&
        !_tambahKePoRevisi &&
        (_poRevisi || _poTerbukaIndex >= 0)) {
      _siapkanPOBaru();
    }
    setState(() {
      _stripTengahTerbuka = true;
      _tombolKuningAktif = (_tombolKuningAktif == tombol) ? '' : tombol;
      poTerbuka = false;
      // V13: pindah panel = niat baru. M+ sesudah LS harus TAMBAH
      // barang baru, bukan merevisi baris PO yang tadi sempat di-tap.
      _poBarisDiedit = -1;
      _resetKeyboard();
    });
  }

  Widget _tombolStripRapi(String label, Color bg, VoidCallback onTap) {
    final gelap = bg == Colors.black ||
        bg == const Color(0xFF1F2A44) ||
        bg == const Color(0xFF2D7DFF);
    return SizedBox(
      height: 30,
      child: ElevatedButton(
        onPressed: onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: gelap ? Colors.white : Colors.black,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          minimumSize: const Size(0, 30),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
              height: 1.0,
            ),
          ),
        ),
      ),
    );
  }

  Widget _stripTengah() {
    if (!_stripTengahTerbuka) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 5),
      decoration: const BoxDecoration(
        color: Color(0xFFFAFAF5),
        border: Border(bottom: BorderSide(color: Color(0xFF2EBD5A), width: 3)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          children: [
            _tombolStripRapi('TAX+', Colors.teal, () => pencet('TAX+')),
            const SizedBox(width: 6),
            _tombolStripRapi('TAX-', Colors.teal, () => pencet('TAX-')),
            const SizedBox(width: 6),
            _tombolStripRapi(
                'SET TAX', const Color(0xFF1F2A44), () => pencet('SET TAX')),
            const SizedBox(width: 6),
            _tombolStripRapi('COST', const Color(0xFF2D7DFF), () => pencet('COST')),
            const SizedBox(width: 6),
            _tombolStripRapi('SELL', const Color(0xFF2D7DFF), () => pencet('SELL')),
            const SizedBox(width: 6),
            _tombolStripRapi(
                'MARGIN', const Color(0xFF2D7DFF), () => pencet('MARGIN')),
            const SizedBox(width: 6),
            _tombolStripRapi(
                'POT', const Color(0xFF2D7DFF), () => pencet('POT')),
            const SizedBox(width: 6),
            _tombolStripRapi(
                'CSM CLR', Colors.grey.shade300, () => pencet('CSM CLR')),
            const SizedBox(width: 6),
            _tombolStripRapi(
                'ROUND: $modeRound', Colors.amber.shade100, () => pencet('ROUND')),
            const SizedBox(width: 6),
            _tombolStripRapi(modeAdd2 ? 'ADD2: ON' : 'ADD2: OFF',
                Colors.amber.shade100, () => pencet('ADD2')),
            const SizedBox(width: 6),
            _tombolStripRapi('✕', Colors.grey.shade300,
                () => setState(() => _stripTengahTerbuka = false)),
          ],
        ),
      ),
    );
  }

  int _mrJumlahBaris() {
    if (steps.isNotEmpty) return steps.length;
    return ref.read(poProvider).items.length;
  }

  Map<String, dynamic> _mrBaris(int i) {
    if (steps.isNotEmpty) {
      final st = steps[i];
      return {
        'jumlah': ((st['jumlah'] as num?)?.toDouble() ?? 0),
        'teks': '${st['rumus'] ?? st['item'] ?? ''}',
      };
    }
    final it = ref.read(poProvider).items[i];
    final jml = (it.qty * it.hargaSatuan).toDouble();
    return {
      'jumlah': jml,
      'teks':
          '${it.namaBarang} : ${formatHasil(it.qty.toDouble())} x ${formatRupiah(it.hargaSatuan)} = ${formatRupiah(jml.toInt())}',
    };
  }

  // FIX MR/MRT (chat ini): jumlah baris yang lagi dijalani MR.
  // Kalau _mrDariPo: baris PO. Kalau tidak: jalur lama _mrJumlahBaris.
  int _mrJumlahBarisAktif() {
    if (_mrDariPo) return ref.read(poProvider).items.length;
    return _mrJumlahBaris();
  }

  // FIX MR/MRT (chat ini): baris yang lagi ditunjuk MR, lengkap dengan
  // kunci 'nama'/'qty'/'harga'/'satuan' untuk teks bawah layar MR.
  // Kunci tambahan ini hanya untuk tampilan — jumlah / simpan / hapus
  // tetap pakai kunci lama ('jumlah'/'teks').
  Map<String, dynamic> _mrBarisAktif() {
    if (_mrDariPo) {
      final po = ref.read(poProvider);
      if (po.items.isEmpty) {
        return {
          'jumlah': 0.0,
          'nama': '',
          'qty': 0.0,
          'harga': 0.0,
          'satuan': 'pcs',
          'teks': '',
        };
      }
      final idx = _mrIndex.clamp(0, po.items.length - 1);
      final it = po.items[idx];
      final jmlPo = _jumlahBarisPo(idx);
      return {
        'jumlah': jmlPo,
        'nama': it.namaBarang,
        'qty': it.qty.toDouble(),
        'harga': it.hargaSatuan.toDouble(),
        'satuan': it.satuan,
        'teks':
            '${it.namaBarang} : ${formatHasil(it.qty.toDouble())} x ${formatRupiah(it.hargaSatuan)} = ${formatRupiah(jmlPo.round())}',
      };
    }
    final n = _mrJumlahBaris();
    if (n == 0) {
      return {
        'jumlah': 0.0,
        'nama': '',
        'qty': 0.0,
        'harga': 0.0,
        'satuan': 'pcs',
        'teks': '',
      };
    }
    final idx = _mrIndex.clamp(0, n - 1);
    final b = _mrBaris(idx);
    if (steps.isNotEmpty && idx >= 0 && idx < steps.length) {
      final st = steps[idx];
      final namaStep =
          '${st['item'] ?? st['rumus'] ?? ''}'.split(':').first.trim();
      return {
        ...b,
        'nama': namaStep,
        'qty': ((st['qty'] as num?)?.toDouble() ?? 0),
        'harga': ((st['harga'] as num?)?.toDouble() ?? 0),
        'satuan': '${st['satuan'] ?? 'pcs'}',
      };
    }
    return {
      ...b,
      'nama': '${b['teks'] ?? ''}'.split(':').first.trim(),
      'qty': 0.0,
      'harga': 0.0,
      'satuan': 'pcs',
    };
  }

  // FIX MR/MRT (chat ini): tap area LUAR kartu baris PO (lingkaran biru)
  // = tampilkan info MR baris itu di layar kalkulator.
  // Hanya layar — baris / PO / step tidak diubah.
  void _tampilMrBarisPo(int i) {
    final po = ref.read(poProvider);
    if (i < 0 || i >= po.items.length) return;
    setState(() {
      _mrDariPo = true;
      _mrtInfoAktif = false;
      _mrtTerbuka = false;
      _mrIndex = i;
      final b = _mrBarisAktif();
      layar = formatHasil((b['jumlah'] as num).toDouble());
      ekspresi = "${b['nama']} • ${i + 1}/${po.items.length}";
      entryBaru = true;
    });
  }

  // FIX MR/MRT (chat ini): tap bar Total Jumlah (lingkaran hijau) =
  // tampilkan info MRT (grand total + info PO) di layar kalkulator.
  // Hanya layar — baris / PO / step tidak diubah.
  void _tampilMrtPo() {
    setState(() {
      _mrtInfoAktif = true;
      _mrtTerbuka = true;
      _mrIndex = -1;
      _mrDariPo = false;
      layar = formatHasil(_totalGrandPo());
      final nama = _pelangganC.text.trim().isEmpty
          ? 'Tanpa Nama'
          : _pelangganC.text.trim();
      ekspresi = '${_nomorPO()} • $nama';
      entryBaru = true;
    });
  }

  // FIX MR/MRT (chat ini): grand total PO. PO yang terbuka = jumlah
  // baris PO (kena chain). Kalau tidak ada baris PO = total step.
  double _totalGrandPo() {
    final po = ref.read(poProvider);
    if (po.items.isNotEmpty) {
      var t = 0.0;
      for (var i = 0; i < po.items.length; i++) {
        t += _jumlahBarisPo(i);
      }
      return t;
    }
    return steps.fold<double>(
        0, (a, st) => a + (((st['jumlah'] as num?)?.toDouble() ?? 0)));
  }

  Widget _stripMRT() {
    final totalStep = steps.fold<double>(
        0, (a, st) => a + (((st['jumlah'] as num?)?.toDouble() ?? 0)));
    final daftar =
        steps.map((st) => 'step; ${st['rumus'] ?? st['item'] ?? ''}').join('; ');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(
        color: Color(0xFFFAFAF5),
        border: Border(
          top: BorderSide(color: Color(0xFF2D7DFF), width: 3),
          bottom: BorderSide(color: Color(0xFF2EBD5A), width: 3),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          Text('MRT TOTAL = ${formatHasil(totalStep)}',
              style:
                  const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
          if (daftar.isNotEmpty) ...[
            const SizedBox(width: 12),
            Text('|  $daftar', style: const TextStyle(fontSize: 12)),
          ],
          const SizedBox(width: 12),
          GestureDetector(
            onTap: () => setState(() => _mrtTerbuka = false),
            child: const Text('✕',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF888888))),
          ),
        ]),
      ),
    );
  }

  Widget _panelForm() {
    final mode = _tombolKuningAktif;
    if (mode.isEmpty) return const SizedBox.shrink();
    const judul = {
      'CEK': 'CEK - Cek & Edit Step',
      'LS': 'LS - List Barang',
      'RIW': 'RIW - Riwayat Log Step',
      'CPS': 'CPS - Copas Teks jadi Step',
      'PO': 'PO - Cari PO Tersimpan',
    };
    Widget isi;
    double tinggi;
    if (mode == 'CEK') {
      isi = _panelCek();
      tinggi = 250;
    } else if (mode == 'LS') {
      isi = _panelLS();
      tinggi = 250;
    } else if (mode == 'RIW') {
      isi = _panelRiw();
      tinggi = 250;
    } else if (mode == 'CPS') {
      isi = _panelCps();
      tinggi = 290;
    } else {
      isi = _panelPO();
      tinggi = 240;
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: const BoxDecoration(
        color: Color(0xFFFAFAF5),
        border: Border(
          top: BorderSide(color: Color(0xFF2D7DFF), width: 3),
          bottom: BorderSide(color: Color(0xFF2EBD5A), width: 3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(judul[mode] ?? mode,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.bold)),
              GestureDetector(
                onTap: () => setState(() {
                  _commitSemuaBarisStep();
                  _tombolKuningAktif = '';
                  _resetKeyboard();
                }),
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Text('Tutup X',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF888888))),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(height: tinggi, child: isi),
        ],
      ),
    );
  }

  Widget _fieldBorderAtas({
    required String label,
    required TextEditingController controller,
    bool angka = false,
    String? tag,
    bool padat = false,
    // FIX CPS (chat ini): kalau diisi, tap field memakai ini, bukan
    // keyboard. Dipakai RIW: tap [Nama Barang] -> buka LS pilih varian.
    // null = perilaku lama (aktifkan keyboard).
    VoidCallback? onTapOverride,
  }) {
    return TextField(
      controller: controller,
      readOnly: true,
      showCursor: true,
      keyboardType: angka ? TextInputType.number : TextInputType.text,
      onTap: onTapOverride ??
          () => _aktifkanField(controller, angka ? 2 : 1, tag: tag),
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: const OutlineInputBorder(),
        contentPadding:
            EdgeInsets.symmetric(horizontal: 10, vertical: padat ? 5 : 8),
      ),
    );
  }

  Widget _barisItem({
    required int index,
    required String tag,
    required TextEditingController cNama,
    required TextEditingController cHarga,
    required TextEditingController cSatuan,
    required TextEditingController cQty,
    required bool dicek,
    // FIX (chat ini): onCek opsional — PO tidak lagi punya checkbox,
    // jadi PO tidak kirim onCek. CEK / RIW tetap kirim seperti lama.
    VoidCallback? onCek,
    required VoidCallback onHapus,
    Widget? tombolExtra,
    bool tampilChain = false,
    List<Map<String, dynamic>> chain = const [],
    List<TextEditingController> chainCtrls = const [],
    VoidCallback? onChainTambah,
    void Function(int j)? onChainOps,
    void Function(int j)? onChainHapus,
    VoidCallback? onMPlus,
    // FIX CPS (chat ini, point 6): tap [Nama Barang] -> LS pilih varian.
    // null = tap nama tetap buka keyboard (CEK / PO).
    VoidCallback? onTapNama,
    // FIX (chat ini): tap ikon di kiri baris -> LS pilih barang/varian.
    // null = kiri baris tetap Checkbox lama (CEK / RIW).
    VoidCallback? onTapIkonGantiBarang,
    // FIX MR/MRT (chat ini): tap area LUAR kartu baris. null = tanpa tap
    // luar (CEK / RIW). PO isi dengan _tampilMrBarisPo(i).
    // Tap field / tombol di dalam kartu tetap menang (tidak tertelan),
    // karena GestureDetector luar hanya kena tap di area kosong kartu.
    VoidCallback? onTapLuar,
  }) {
    return GestureDetector(
      onTap: onTapLuar,
      behavior: HitTestBehavior.translucent,
      child: Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(
            color: dicek ? Colors.teal : Colors.grey.shade300,
            width: dicek ? 2 : 1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            SizedBox(
                width: 36,
                // FIX (chat ini): baris PO tidak lagi pakai Checkbox
                // _poTerpilih. Di tempat checkbox lama tampil ikon
                // ganti barang (swap) -> tap buka LS pilih barang/varian.
                // Baris CEK / RIW tetap Checkbox seperti lama.
                child: onTapIkonGantiBarang != null
                    ? InkWell(
                        onTap: onTapIkonGantiBarang,
                        borderRadius: BorderRadius.circular(18),
                        child: const Icon(Icons.swap_horiz,
                            color: Colors.teal, size: 26),
                      )
                    : Checkbox(
                        value: dicek,
                        onChanged: (_) => onCek?.call())),
            Expanded(
              child: _fieldBorderAtas(
                  label: 'Nama Barang',
                  controller: cNama,
                  tag: '$tag-$index-nama',
                  onTapOverride: onTapNama),
            ),
            IconButton(
              icon: const Icon(Icons.delete, size: 20, color: Colors.red),
              onPressed: onHapus,
            ),
            if (tombolExtra != null) tombolExtra,
          ]),
          const SizedBox(height: 8),
          Builder(builder: (ctx) {
            // V20 FIX ANALYZER: `?? 0.0` bukan `?? 0` — angka bulat bikin
            // tipe acuanNow jadi num, lalu satuanDef num, lalu
            // _satuanBaseline.putIfAbsent (minta double) error.
            final acuanNow = double.tryParse(
                    cHarga.text.replaceAll(RegExp(r'[^0-9.]'), '')) ??
                0.0;
            final acuanLS = _acuanDariLS['$tag-$index'];
            // V20: baris tanpa acuan LS (tambahbarang biasa / PO tersimpan)
            // HARUS tampil [Harga] = harga input persis, [Angka Satuan] = 1.
            // Dulu default pakai _pecahOtomatis: 5000 dibelah jadi 2500 x 2,
            // 20000 jadi 10000 x 2 — [Harga] tampil SEPARUH harga input,
            // lalu kalau user "betulkan" jadi 5000, acuannya jadi 5000 x 2
            // = 10000 (berubah sendiri tiap commit). _pecahOtomatis tidak
            // lagi dipakai untuk default baris; hanya baris LS varian yang
            // punya pecah (ps, pu) dari _acuanDariLS.
            final satuanDef = acuanLS != null
                ? (acuanLS['hargaSatuan'] as double)
                : acuanNow;
            // V20 FIX ANALYZER: `: 1.0` bukan `: 1` — angka bulat bikin
            // tipe bagiDef2 jadi num, lalu unitNow num, lalu
            // _acuanDariOp(satuanNow, unitNow, ...) error 997:57.
            final bagiDef2 = acuanLS != null
                ? (acuanLS['angkaSatuan'] as double)
                : 1.0;
            final keyOp = '$tag-$index-op';
            _opPecah.putIfAbsent(
                keyOp, () => acuanLS != null ? (acuanLS['op']?.toString() ?? 'x') : 'x');
            final opPecah = _opPecah[keyOp] ?? 'x';
            final keyUnit = '$tag-$index-unit';
            final keySatuan = '$tag-$index-satuanHarga';
            _pecahCtrls.putIfAbsent(
                keyUnit, () => TextEditingController(text: '${bagiDef2.toInt()}'));
            _pecahCtrls.putIfAbsent(
                keySatuan, () => TextEditingController(text: '${satuanDef.toInt()}'));
            final satuanNow = double.tryParse(_pecahCtrls[keySatuan]!
                    .text
                    .replaceAll(RegExp(r'[^0-9.]'), '')) ??
                satuanDef;
            final unitNow = double.tryParse(_pecahCtrls[keyUnit]!
                    .text
                    .replaceAll(RegExp(r'[^0-9.]'), '')) ??
                bagiDef2;
            _satuanBaseline.putIfAbsent(keySatuan, () => satuanDef);
            final patokan = _satuanBaseline[keySatuan]!;
            final persenEdit =
                patokan == 0 ? 0.0 : (satuanNow - patokan) / patokan * 100;
            final acuanUpdate = _acuanDariOp(satuanNow, unitNow, opPecah);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 104,
                      child: _fieldBorderAtas(
                        label: 'Harga',
                        controller: _pecahCtrls[keySatuan]!,
                        angka: true,
                        tag: '$keySatuan-harga',
                      ),
                    ),
                    SizedBox(
                      width: 36,
                      height: 36,
                      child: InkWell(
                        onTap: () => setState(() {
                          _opPecah[keyOp] = opPecah == 'x' ? '÷' : 'x';
                          if (acuanUpdate > 0) {
                            cHarga.text = '${acuanUpdate.toInt()}';
                          }
                        }),
                        borderRadius: BorderRadius.circular(18),
                        child: Container(
                          decoration: BoxDecoration(
                            color: opPecah == '÷'
                                ? Colors.teal.shade100
                                : Colors.orange.shade100,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.grey.shade400),
                          ),
                          child: Center(
                            child: Text(
                              opPecah,
                              style: const TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 56,
                      child: _fieldBorderAtas(
                        label: 'Angka Satuan',
                        controller: _pecahCtrls[keyUnit]!,
                        angka: true,
                        tag: '$keyUnit-unit',
                      ),
                    ),
                    const Text('x',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                    SizedBox(
                      width: 64,
                      child: _fieldBorderAtas(
                        label: 'Qty',
                        controller: cQty,
                        angka: true,
                        tag: '$tag-$index-qty',
                      ),
                    ),
                    // V17 (BIRU = FORM TAMBAH BARANG): field Satuan selama
                    // ini TIDAK dirender di baris ini, padahal controller-nya
                    // sudah ada (cSatuan dari step / PO). Sekarang tampil:
                    // [Harga] x [Qty] [Satuan] [chain...] [+] [M+].
                    // Tanpa angka:true supaya bisa huruf (kilo, sak)
                    // maupun angka, dan bisa diedit lewat keyboard bawah.
                    // V18 (FIX SATUAN "nit"): lebar 72dp terlalu sempit
                    // untuk font matrixdot — teks "unit" tidak muat, field
                    // ter-scroll ke kursor, huruf "u" terpotong sehingga
                    // kelihatan "nit". Dilebarkan ke 96dp supaya "unit",
                    // "kilo", "sak" tampil penuh.
                    SizedBox(
                      width: 96,
                      child: _fieldBorderAtas(
                        label: 'Satuan',
                        controller: cSatuan,
                        tag: '$tag-$index-satuan',
                      ),
                    ),
                    for (var j = 0; j < chain.length; j++) ...[
                      SizedBox(
                        width: 44,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                              padding: EdgeInsets.zero),
                          onPressed: () => onChainOps?.call(j),
                          child: Text(
                            chain[j]['ops']?.toString() ?? 'x',
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 72,
                        child: _fieldBorderAtas(
                          label: 'Step',
                          controller: chainCtrls[j],
                          angka: true,
                          tag: '$tag-$index-chain-$j',
                        ),
                      ),
                      InkWell(
                        onTap: () => onChainHapus?.call(j),
                        child: const Icon(Icons.close,
                            size: 18, color: Colors.red),
                      ),
                    ],
                    // V12 (KOREKSI): + di kartu ini = onChainTambah —
                    // nambah step chain (x, ÷, +, -, POT). TIDAK buka LS.
                    // Tambah barang pakai tombol besar + di baris chip PO.
                    if (onChainTambah != null)
                      OutlinedButton(
                          onPressed: onChainTambah, child: const Text('+')),
                    if (onMPlus != null)
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.green),
                        onPressed: onMPlus,
                        child: const Text('M+'),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Row(children: [
                  Expanded(
                    child: Text(
                      '${persenEdit.toStringAsFixed(1)}% dari ${formatRupiah(patokan.toInt())}  •  Harga ${formatRupiah(satuanNow.toInt())} $opPecah ${unitNow.toStringAsFixed(unitNow % 1 == 0 ? 0 : 1)} = Harga Acuan ${formatRupiah(acuanUpdate.toInt())}',
                      style: const TextStyle(fontSize: 11, color: Colors.grey),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      cHarga.text = '${acuanUpdate.toInt()}';
                      setState(() {});
                    },
                    child:
                        const Text('Terapkan', style: TextStyle(fontSize: 11)),
                  ),
                ]),
              ],
            );
          }),
        ],
      ),
      ),
    );
  }

  String _nomorPO() => 'B.W - ${_poNomor.toString().padLeft(6, '0')}B.I';

  String _namaDariStep(Map<String, dynamic> st) {
    final itemStr = '${st['item'] ?? ''}';
    if (itemStr.contains(' : ')) {
      return itemStr.split(' : ').first.trim();
    }
    return itemStr;
  }

  List<Map<String, dynamic>> _daftarPelanggan() {
    // FIX WIRING lingkaran hijau: map sekarang membawa [alamat] juga.
    // Versi lama map cuma {nama: wa}, jadi m['alamat'] di
    // _pilihSaranPelanggan / _autoLengkapiPelanggan SELALU kosong dan
    // tap saran tidak pernah mengisi alamat. Ini biang alamat tidak
    // pernah keisi walau history sudah punya alamat.
    final map = <String, Map<String, String>>{};
    for (final c in ref.read(customerProvider)) {
      final nm = c.namaOrang.trim();
      if (nm.isEmpty) continue;
      map[nm] = {
        'wa': c.nomorWA.trim(),
        'alamat': c.alamat.trim(),
      };
    }
    for (final p in _poTersimpan) {
      final nm = '${p['pelanggan'] ?? ''}'.trim();
      if (nm.isEmpty || nm == 'Tanpa Nama') continue;
      final wa = '${p['nomorWA'] ?? ''}'.trim();
      final alamat = '${p['alamat'] ?? ''}'.trim();
      final lama = map[nm];
      if (lama == null) {
        map[nm] = {'wa': wa, 'alamat': alamat};
      } else {
        // Isi field yang masih kosong dari PO tersimpan, jangan timpa
        // yang sudah ada (aturan merge yang sama seperti tambah()).
        if (lama['wa']!.isEmpty) lama['wa'] = wa;
        if (lama['alamat']!.isEmpty) lama['alamat'] = alamat;
      }
    }
    final list = map.entries
        .map((e) =>
            {'nama': e.key, 'wa': e.value['wa'] ?? '', 'alamat': e.value['alamat'] ?? ''})
        .toList();
    return list.reversed.toList();
  }

  List<Map<String, dynamic>> _saranPelanggan() {
    final daftar = _daftarPelanggan();
    final diWA = identical(_ctrlKeyboard, _nomorWAC);
    final q = (diWA ? _nomorWAC.text : _pelangganC.text).trim().toLowerCase();
    bool cocok(Map<String, dynamic> m) {
      if (q.isEmpty) return true;
      if (diWA) {
        return ('${m['wa'] ?? ''}').toLowerCase().contains(q) ||
            ('${m['nama'] ?? ''}').toLowerCase().contains(q);
      }
      return ('${m['nama'] ?? ''}').toLowerCase().contains(q);
    }

    final hasil = daftar.where(cocok).toList();
    bool diawali(Map<String, dynamic> m) {
      if (q.isEmpty) return false;
      if (diWA) {
        return ('${m['wa'] ?? ''}').toLowerCase().startsWith(q) ||
            ('${m['nama'] ?? ''}').toLowerCase().startsWith(q);
      }
      return ('${m['nama'] ?? ''}').toLowerCase().startsWith(q);
    }

    hasil.sort((a, b) => (diawali(b) ? 1 : 0) - (diawali(a) ? 1 : 0));
    return hasil;
  }

  void _pilihSaranPelanggan(Map<String, dynamic> m) {
    // FIX WIRING lingkaran hijau: tap saran = terapkan orang itu ke
    // ketiga kolom sekaligus lewat helper yang sama dengan tap 'Orang'.
    // Versi lama cuma isi field yang non-empty + alamatnya selalu kosong
    // karena _daftarPelanggan tidak membawa alamat (lihat EDIT4).
    _terapkanPelangganPilihan(Customer(
      id: '',
      namaOrang: '${m['nama'] ?? ''}',
      nomorWA: '${m['wa'] ?? ''}',
      alamat: '${m['alamat'] ?? ''}',
    ));
    setState(() {
      _sembunyiSaranPelanggan = true;
      _resetKeyboard();
    });
  }

  void _autoLengkapiPelanggan() {
    final daftar = _daftarPelanggan();
    final namaKetik = _pelangganC.text.trim().toLowerCase();
    final waKetik = _nomorWAC.text.trim();
    if (identical(_ctrlKeyboard, _pelangganC) &&
        namaKetik.isNotEmpty &&
        waKetik.isEmpty) {
      for (final m in daftar) {
        if (m['nama']!.toLowerCase() == namaKetik &&
            (m['wa'] ?? '').isNotEmpty) {
          _nomorWAC.text = m['wa']!;
          if ((m['alamat'] ?? '').toString().isNotEmpty) {
            _alamatC.text = '${m['alamat']}';
          }
          break;
        }
      }
    } else if (identical(_ctrlKeyboard, _nomorWAC) &&
        waKetik.isNotEmpty &&
        _pelangganC.text.trim().isEmpty) {
      for (final m in daftar) {
        if (_normalisasiWA('${m['wa'] ?? ''}') == _normalisasiWA(waKetik) &&
            (m['nama'] ?? '').isNotEmpty) {
          _pelangganC.text = m['nama']!;
          if ((m['alamat'] ?? '').toString().isNotEmpty) {
            _alamatC.text = '${m['alamat']}';
          }
          break;
        }
      }
    }
  }

  bool _sembunyiSaranField = false;
  TextEditingController? _satuanCtrlDialog;
  final Set<String> _lsExpand = {};

  Map<String, dynamic>? _barangDariNama(String ketik) {
    final q = ketik.trim().toLowerCase();
    if (q.isEmpty) return null;
    for (final b in daftarBarang) {
      if ('${b['nama'] ?? ''}'.trim().toLowerCase() == q) return b;
    }
    return null;
  }

  List<Map<String, dynamic>> _saranNamaBarang(String q) {
    final query = q.trim().toLowerCase();
    if (query.isEmpty) return [];
    final cocok = daftarBarang
        .where((b) =>
            '${b['nama'] ?? ''}'.toLowerCase().contains(query) &&
            '${b['nama'] ?? ''}'.toLowerCase() != query)
        .toList();
    cocok.sort((a, b) =>
        ('${b['nama'] ?? ''}'.toLowerCase().startsWith(query) ? 1 : 0) -
        ('${a['nama'] ?? ''}'.toLowerCase().startsWith(query) ? 1 : 0));
    return cocok.take(8).toList();
  }

  List<String> _saranSatuan(String q) {
    final query = q.trim().toLowerCase();
    if (query.isEmpty) return [];
    final cocok = daftarSatuan
        .where(
            (x) => x.toLowerCase().contains(query) && x.toLowerCase() != query)
        .toList();
    cocok.sort((a, b) =>
        (b.toLowerCase().startsWith(query) ? 1 : 0) -
        (a.toLowerCase().startsWith(query) ? 1 : 0));
    return cocok.take(6).toList();
  }

  List<String> _saranVarian(String q) {
    final query = q.trim().toLowerCase();
    if (query.isEmpty) return [];
    final semua = <String>{};
    for (final b in daftarBarang) {
      for (final v in '${b['varian'] ?? ''}'.split(',')) {
        final t = v.trim();
        if (t.isNotEmpty) semua.add(t);
      }
    }
    final cocok = semua
        .where(
            (x) => x.toLowerCase().contains(query) && x.toLowerCase() != query)
        .toList();
    cocok.sort((a, b) =>
        (b.toLowerCase().startsWith(query) ? 1 : 0) -
        (a.toLowerCase().startsWith(query) ? 1 : 0));
    return cocok.take(5).toList();
  }

  Map<String, TextEditingController>? _ctrlsBaris(String tag) {
    final parts = tag.split('-');
    if (parts.length < 3) return null;
    if (parts[0] == 'po') return _poCtrls;
    if (parts[0] == 'step') return _stepCtrls;
    return null;
  }

  void _koreksiOtomatis(String tag) {
    final ctrls = _ctrlsBaris(tag);
    if (ctrls == null) return;
    final parts = tag.split('-');
    final key = '${parts[1]}-${parts[2]}';
    if (parts[2] == 'nama') {
      final c = ctrls[key];
      if (c == null) return;
      final b = _barangDariNama(c.text);
      if (b == null) return;
      if (c.text != '${b['nama']}') c.text = '${b['nama']}';
      final h = ctrls['${parts[1]}-harga'];
      if (h != null && h.text.trim().isEmpty) h.text = '${b['harga1'] ?? ''}';
      final st = ctrls['${parts[1]}-satuan'];
      if (st != null && st.text.trim().isEmpty) st.text = '${b['satuan'] ?? ''}';
    } else if (parts[2] == 'satuan') {
      final c = ctrls[key];
      if (c == null) return;
      final ketik = c.text.trim();
      if (ketik.isEmpty) return;
      for (final x in daftarSatuan) {
        if (x.toLowerCase() == ketik.toLowerCase() && x != ketik) {
          c.text = x;
          break;
        }
      }
    }
  }

  List<Map<String, dynamic>> _saranFieldAktif() {
    if (_sembunyiSaranField) return [];
    final tag = _tagKeyboardAktif;
    if (tag == null || _ctrlKeyboard == null) return [];
    final ctrls = _ctrlsBaris(tag);
    if (ctrls == null) return [];
    final parts = tag.split('-');
    final key = '${parts[1]}-${parts[2]}';
    final c = ctrls[key];
    if (c == null) return [];
    if (parts[2] == 'nama') {
      return _saranNamaBarang(c.text)
          .map((b) => {
                'jenis': 'nama',
                'label': '${b['nama']}',
                'sub':
                    '${formatRupiah(int.tryParse('${b['harga1'] ?? ''}') ?? 0)} / ${b['satuan'] ?? ''}',
                'barang': b,
              })
          .toList();
    }
    if (parts[2] == 'satuan') {
      return _saranSatuan(c.text)
          .map((x) => {'jenis': 'satuan', 'label': x, 'sub': '', 'satuan': x})
          .toList();
    }
    return [];
  }

  void _pilihSaranField(Map<String, dynamic> item) {
    final tag = _tagKeyboardAktif;
    final ctrls = tag == null ? null : _ctrlsBaris(tag);
    if (tag == null || ctrls == null) return;
    final parts = tag.split('-');
    final key = '${parts[1]}-${parts[2]}';
    setState(() {
      if (item['jenis'] == 'nama') {
        final b = item['barang'] as Map<String, dynamic>;
        ctrls[key]?.text = '${b['nama']}';
        final h = ctrls['${parts[1]}-harga'];
        if (h != null && h.text.trim().isEmpty) h.text = '${b['harga1'] ?? ''}';
        final st = ctrls['${parts[1]}-satuan'];
        if (st != null && st.text.trim().isEmpty) st.text = '${b['satuan'] ?? ''}';
      } else if (item['jenis'] == 'satuan') {
        ctrls[key]?.text = '${item['satuan']}';
      }
    });
  }

  Widget _stripSaranField() {
    final saran = _saranFieldAktif();
    if (saran.isEmpty) return const SizedBox.shrink();
    return Container(
      height: 36,
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: Colors.teal.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.teal.shade200),
      ),
      child: Row(children: [
        const Icon(Icons.lightbulb, size: 16, color: Colors.teal),
        const SizedBox(width: 4),
        Expanded(
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: saran.length,
            separatorBuilder: (_, __) => const SizedBox(width: 4),
            itemBuilder: (_, i) {
              final it = saran[i];
              return ActionChip(
                label: Text(
                  '${it['label']}${it['sub'] == '' ? '' : '  •  ${it['sub']}'}',
                  style: const TextStyle(fontSize: 12),
                ),
                backgroundColor: Colors.white,
                onPressed: () => _pilihSaranField(it),
              );
            },
          ),
        ),
        IconButton(
          icon: const Icon(Icons.close, size: 16),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
          onPressed: () => setState(() => _sembunyiSaranField = true),
        ),
      ]),
    );
  }

  Widget _chipSaranForm(
      List<String> calon, TextEditingController c, StateSetter setSheet) {
    if (calon.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 2),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: calon
            .map((x) => ActionChip(
                  label: Text(x, style: const TextStyle(fontSize: 11)),
                  onPressed: () => setSheet(() => c.text = x),
                ))
            .toList(),
      ),
    );
  }

  double _hitungChain(
      double harga, double qty, List<Map<String, dynamic>> chain) {
    var hasil = harga * qty;
    for (final pr in chain) {
      final ops = pr['ops']?.toString() ?? 'x';
      final angka = (pr['angka'] as num?)?.toDouble() ?? 0;
      if (ops == 'x') {
        hasil *= angka;
      } else if (ops == '÷') {
        if (angka != 0) hasil /= angka;
      } else if (ops == '+') {
        hasil += angka;
      } else if (ops == '-') {
        hasil -= angka;
      } else if (ops == 'POT') {
        // POT = Step diskon: posisi di rantai yang menentukan kapan dipotong.
        hasil *= (1 - (angka.clamp(0, 100) / 100));
      }
    }
    return hasil;
  }

  void _syncChainCtrls() {
    final kunciBaru = <String>{};
    for (var i = 0; i < steps.length; i++) {
      final chain = (steps[i]['chain'] as List?) ?? [];
      for (var j = 0; j < chain.length; j++) {
        final k = 'step-$i-chain-$j';
        kunciBaru.add(k);
        _chainCtrls.putIfAbsent(
          k,
          () => TextEditingController(
              text: '${((chain[j] as Map)['angka'] as num?)?.toDouble() ?? 0}'),
        );
      }
    }
    final keysToRemove =
        _chainCtrls.keys.where((k) => !kunciBaru.contains(k)).toList();
    for (final k in keysToRemove) {
      _chainCtrls.remove(k)?.dispose();
    }
  }

  void _bangunStepCtrls() {
    _disposeMapCtrls(_stepCtrls);
    _tipeHargaStep = {};
    for (var i = 0; i < steps.length; i++) {
      final st = steps[i];
      _stepCtrls['$i-nama'] = TextEditingController(text: _namaDariStep(st));
      _stepCtrls['$i-harga'] = TextEditingController(
          text: '${((st['harga'] as num?)?.toDouble() ?? 0).toInt()}');
      _stepCtrls['$i-satuan'] =
          TextEditingController(text: '${st['satuan'] ?? ''}');
      _stepCtrls['$i-qty'] =
          TextEditingController(
              text: formatHasil((st['qty'] as num?)?.toDouble() ?? 0));
      _stepCtrls['$i-step'] =
          TextEditingController(text: '${st['rumus'] ?? st['item'] ?? ''}');
      _tipeHargaStep[i] = '${st['tipeHarga'] ?? 'SATUAN'}';
      if (st['opPecah'] != null) {
        _opPecah['step-$i-op'] = st['opPecah'].toString();
      }
    }
  }

  void _commitBaris(String tag) {
    _koreksiOtomatis(tag);
    final parts = tag.split('-');
    if (parts.length < 3) return;
    final idx = int.tryParse(parts[1]) ?? -1;
    if (idx < 0) return;
    if (parts[0] == 'po') {
      // V21: commit dari kotak pecah (tag 'po-i-satuanHarga-harga' /
      // 'po-i-unit-unit') -> dorong pecah ke [Harga] baris itu saja.
      // Commit dari kotak lain ([Harga], Qty, Satuan, chain) -> [Harga]
      // tetap seperti yang diketik, tidak dihitung ulang dari pecah.
      if (tag.contains('-satuanHarga-') || tag.contains('-unit-')) {
        _commitSemuaBarisPO(pecahBaru: {idx});
      } else {
        _commitSemuaBarisPO();
      }
    } else if (parts[0] == 'step') {
      _commitBarisStep(idx);
    }
  }

  void _commitBarisStep(int i) {
    if (i < 0 || i >= steps.length) return;
    final nama = _stepCtrls['$i-nama']?.text.trim() ?? '';
    final harga = double.tryParse(
            (_stepCtrls['$i-harga']?.text ?? '').replaceAll(RegExp(r'[^0-9.]'), '')) ??
        0;
    final satuan = _stepCtrls['$i-satuan']?.text.trim() ?? '';
    final qty = double.tryParse(
            (_stepCtrls['$i-qty']?.text ?? '').replaceAll(RegExp(r'[^0-9.]'), '')) ??
        0;
    final chainLama = (steps[i]['chain'] as List?) ?? [];
    final chainBaru = <Map<String, dynamic>>[];
    for (var j = 0; j < chainLama.length; j++) {
      final opsJ = (chainLama[j] as Map)['ops']?.toString() ?? 'x';
      final angkaJ = double.tryParse((_chainCtrls['step-$i-chain-$j']?.text ?? '')
              .replaceAll(RegExp(r'[^0-9.]'), '')) ??
          0;
      // V20: bawa flag 'user' supaya chain [+] CEK tidak kena dedup saat
      // step masuk PO (_bacaBarisPO hanya dedup chain non-user).
      chainBaru.add({
        'ops': opsJ,
        'angka': angkaJ,
        'user': (chainLama[j] as Map)['user'] == true,
        // FIX REVIEW V26 (2.3): provenance tidak boleh hilang saat
        // commit baris step.
        'source': (chainLama[j] as Map)['source']?.toString() ?? '',
      });
    }
    final jumlah = _hitungChain(harga, qty, chainBaru);
    final tipe = _tipeHargaStep[i] ?? 'SATUAN';
    var rumus = '${formatRupiah(harga.toInt())} x ${formatHasil(qty)}';
    for (final pr in chainBaru) {
      rumus +=
          " ${pr['ops']} ${formatHasil((pr['angka'] as num?)?.toDouble() ?? 0)}";
    }
    rumus += ' = ${formatRupiah(jumlah.toInt())}';
    setState(() {
      steps[i] = {
        'item': '$nama : $rumus',
        'rumus': rumus,
        'harga': harga,
        'qty': qty,
        'jumlah': jumlah,
        'satuan': satuan,
        'tipeHarga': tipe,
        'chain': chainBaru,
        'opPecah': _opPecah['step-$i-op'] ?? 'x',
      };
    });
  }

  void _commitSemuaBarisStep() {
    for (var i = 0; i < steps.length; i++) {
      _commitBarisStep(i);
    }
  }

  // V21 HARGA ACUAN KUNCI: [Harga] yang diketik user adalah acuan.
  // Kotak pecah (Harga Acuan + Angka Satuan) HANYA mendorong ke [Harga]
  // pada saat kotak pecah baris itu sendiri yang diedit (commit lewat
  // _commitBaris dengan tag pecah -> pecahBaru berisi i). Commit lain
  // (M+, =, save, ganti PO) TIDAK boleh menghitung ulang [Harga] dari
  // kotak pecah — kotak pecah bisa berisi angka lama / step lain, dan
  // itulah yang dulu membuat [Harga] berubah kacau tiap hitung ulang.
  // Ops [step] (chain) tetap di kotaknya sendiri, hanya mengubah 'jumlah'
  // lewat _hitungChain, tidak pernah dilipat ke [Harga].
  List<Map<String, dynamic>> _bacaBarisPO({Set<int> pecahBaru = const {}}) {
    final po = ref.read(poProvider);
    final list = <Map<String, dynamic>>[];
    for (var i = 0; i < po.items.length; i++) {
      final nama = _poCtrls['$i-nama']?.text.trim() ?? po.items[i].namaBarang;
      var harga = double.tryParse(
              (_poCtrls['$i-harga']?.text ?? '').replaceAll(RegExp(r'[^0-9.]'), '')) ??
          po.items[i].hargaSatuan.toDouble();
      // FIX 772JT: Angka Satuan (pu) dicatat untuk dedup chain di bawah.
      // Hanya berlaku kalau pecah baru saja mendorong [Harga] baris ini:
      // harga sudah = pecah(ps, pu), jadi chain 'x pu' / '÷ pu' duplikat.
      // Kalau pecah tidak mendorong, pu basi tidak boleh memakan step user.
      var puDedup = 0.0;
      var pecahAktif = false;
      if (pecahBaru.contains(i)) {
        final pecahSatuanC = _pecahCtrls['po-$i-satuanHarga'];
        final pecahUnitC = _pecahCtrls['po-$i-unit'];
        if (pecahSatuanC != null && pecahUnitC != null) {
          final ps = double.tryParse(
                  pecahSatuanC.text.replaceAll(RegExp(r'[^0-9.]'), '')) ??
              0;
          final pu = double.tryParse(
                  pecahUnitC.text.replaceAll(RegExp(r'[^0-9.]'), '')) ??
              0;
          if (ps > 0 && pu > 0) {
            harga = _acuanDariOp(ps, pu, _opPecah['po-$i-op'] ?? 'x');
            puDedup = pu;
            pecahAktif = true;
          }
        }
      }
      // FIX 772JT: Angka Satuan (pu) dicatat untuk dedup chain di bawah.
      // Harga sudah = pecah(ps, pu), jadi chain 'x pu' / '÷ pu' adalah duplikat.
      final satuan = _poCtrls['$i-satuan']?.text.trim() ?? po.items[i].satuan;
      final qty = double.tryParse(
              (_poCtrls['$i-qty']?.text ?? '').replaceAll(RegExp(r'[^0-9.]'), '')) ??
          po.items[i].qty.toDouble();
      final step = _poCtrls['$i-step']?.text.trim() ?? '';
      // Chain baris PO ikut dihitung: tanpa chain hasilnya qty x harga,
      // dengan chain hasilnya qty x harga lalu op rantai berurutan.
      final chainHitung = <Map<String, dynamic>>[];
      final chainRow = _poChain[i] ?? [];
      for (var j = 0; j < chainRow.length; j++) {
        // V20: bawa flag 'user' — chain dari tombol [+] user tidak boleh
        // kena dedup di bawah. Tanpa flag ini, chain 'x Qty' / 'x pu' yang
        // diketik user ikut dibuang kalau angkanya sama dengan Qty / pu.
        chainHitung.add({
          'ops': (chainRow[j] as Map)['ops']?.toString() ?? 'x',
          'angka': double.tryParse(
                  (_chainCtrls['po-$i-chain-$j']?.text ?? '')
                      .replaceAll(RegExp(r'[^0-9.]'), '')) ??
              ((chainRow[j] as Map)['angka'] as num?)?.toDouble() ??
              0,
          'user': (chainRow[j] as Map)['user'] == true,
          // FIX REVIEW V26 (2.3): provenance chain. Dedup hanya boleh
          // membuang chain yang MEMANG dibuat sebagai duplikat
          // ('qtyDup' / 'pecahDup'), bukan sembarang chain yang
          // angkanya kebetulan sama dengan qty / Angka Satuan.
          'source': (chainRow[j] as Map)['source']?.toString() ?? '',
        });
      }
      // FIX 772JT: buang SATU chain duplikat per baris — bukan semua chain.
      // - chain 'x Qty' dibuang: Qty sudah dikali di harga * qty.
      //   Contoh duplikat: Harga 20.000, A 2, Qty 70, chain 'x 70'
      //   -> tanpa fix: 20.000 x 2 x 70 x 70 = 196.000.000 (salah).
      // - chain 'x AngkaSatuan' / '÷ AngkaSatuan' dibuang kalau pecah aktif:
      //   harga sudah = pecah(Harga, AngkaSatuan).
      // - Chain lain TETAP jalan: POT, +, -, ÷ angka lain, x angka lain.
      final chainBersih = <Map<String, dynamic>>[];
      var buangQty = false;
      var buangPecah = false;
      for (final pr in chainHitung) {
        final opsPr = pr['ops']?.toString() ?? 'x';
        final angkaPr = (pr['angka'] as num?)?.toDouble() ?? 0;
        // V20: chain yang ditambah user lewat [+] TIDAK pernah didedup,
        // berapa pun angkanya. Dedup hanya untuk chain otomatis/salinan
        // (misal dari step) yang duplikat Qty / Angka Satuan.
        final isUser = pr['user'] == true;
        if (isUser) {
          chainBersih.add(pr);
          continue;
        }
        // FIX REVIEW V26 (2.3): dedup berbasis provenance.
        // 'qtyDup'/'pecahDup' -> buang kalau memang duplikat.
        // 'step' -> JANGAN PERNAH didedup (step asli user).
        // Kosong (chain lama sebelum V26) -> perilaku lama berbasis
        // nilai, supaya arsip lama tidak berubah hasilnya.
        final src = pr['source']?.toString() ?? '';
        if (src == 'step') {
          chainBersih.add(pr);
          continue;
        }
        if (src == 'qtyDup') {
          if (!buangQty && opsPr == 'x' && qty > 0 && angkaPr == qty) {
            buangQty = true;
            continue;
          }
          chainBersih.add(pr);
          continue;
        }
        if (src == 'pecahDup') {
          if (pecahAktif &&
              !buangPecah &&
              (opsPr == 'x' || opsPr == '÷') &&
              puDedup > 0 &&
              angkaPr == puDedup) {
            buangPecah = true;
            continue;
          }
          chainBersih.add(pr);
          continue;
        }
        if (!buangQty && opsPr == 'x' && qty > 0 && angkaPr == qty) {
          buangQty = true;
          continue;
        }
        if (pecahAktif &&
            !buangPecah &&
            (opsPr == 'x' || opsPr == '÷') &&
            puDedup > 0 &&
            angkaPr == puDedup) {
          buangPecah = true;
          continue;
        }
        chainBersih.add(pr);
      }
      list.add({
        'nama': nama,
        'harga': harga,
        'satuan': satuan,
        'qty': qty,
        'step': step,
        'jumlah': _hitungChain(harga, qty, chainBersih),
        'tipeHarga': _tipeHargaPO[i] ?? 'SATUAN',
        // V20: chain ikut dikembalikan supaya _simpanPO bisa menyimpan
        // chain per baris dan _poKeIndex/_muatPO bisa memulihkannya.
        'chain': chainBersih,
      });
    }
    return list;
  }

  void _tulisUlangPO(List<Map<String, dynamic>> items) {
    final notif = ref.read(poProvider.notifier);
    notif.bersihkan();
    if (items.isEmpty) {
      _bersihkanSemuaStatePecah('po');
      _poChain.clear();
      _tipeHargaPO.clear();
      _disposeMapCtrls(_poCtrls);
      _habisMPlus = false;
      _poPernahMPlus = false;
      return;
    }
    for (final m in items) {
      final nama = '${m['nama'] ?? ''}'.trim();
      final qty = ((m['qty'] as num?)?.toDouble() ?? 0);
      final harga = ((m['harga'] as num?)?.toDouble() ?? 0).round();
      final satuan = '${m['satuan'] ?? 'pcs'}'.trim();
      if (nama.isEmpty && qty == 0 && harga == 0) continue;
      // FIX REVIEW V26 (1.4): jangan bulatkan qty ke teks parser.
      // Dulu qty 2.5 ditulis "3 x ..." -> jadi 3. Sekarang teks
      // parser memakai qty apa adanya ("2.5 x ...").
      // CATATAN: PoItem.qty di model masih int, jadi qty desimal
      // tetap dibulatkan model di copyWith di bawah. Kalau mau qty
      // desimal penuh (kg), ubah PoItem.qty jadi double di model.
      final qtyTeks = qty % 1 == 0 ? '${qty.toInt()}' : '$qty';
      final parsed = parseInputCepat('$qtyTeks x $nama $harga');
      if (parsed != null) {
        notif.tambahItem(parsed.copyWith(
          qty: qty.round() == qty ? qty.round() : parsed.qty,
          satuan: satuan.isEmpty ? 'pcs' : satuan,
        ));
      } else {
        notif.tambahItem(PoItem(
          namaBarang: nama.isEmpty ? 'Barang' : nama,
          qty: qty.round() <= 0 ? 1 : qty.round(),
          hargaSatuan: harga,
          satuan: satuan.isEmpty ? 'pcs' : satuan,
        ));
      }
    }
  }

  // V21: pecahBaru = index baris yang kotak pecahnya baru diedit.
  // Hanya baris itu yang [Harga]-nya dihitung ulang dari kotak pecah.
  void _commitSemuaBarisPO({Set<int> pecahBaru = const {}}) {
    _tulisUlangPO(_bacaBarisPO(pecahBaru: pecahBaru));
    // V19: tulis balik hasil parse ke kotak ANGKA — "2500000(" tampil lagi
    // jadi "2500000", "61.0" jadi "61". Kotak selalu menunjukkan angka yang
    // dipakai hitung, bukan sisa ketikan mentah. Dibaca dari poProvider
    // (bukan data mentah) supaya index tidak geser kalau ada baris kosong
    // yang dibuang _tulisUlangPO. Nama/Satuan (teks) SENGAJA tidak
    // disentuh supaya ketikan user tidak tertimpa.
    final items = ref.read(poProvider).items;
    for (var i = 0; i < items.length; i++) {
      final it = items[i];
      // _poCtrls['$i-harga'] = Harga Acuan tersembunyi (bukan kotak tampil).
      _poCtrls['$i-harga']?.text = '${(it.hargaSatuan as num).round()}';
      _poCtrls['$i-qty']?.text = formatHasil((it.qty as num).toDouble());
    }
    // Kotak TAMPIL [Harga] + [Angka Satuan] (pecah) + [Step] chain: buang
    // karakter selain digit/titik supaya simbol keyboard tidak tertinggal.
    for (final k in _pecahCtrls.keys.where((k) => k.startsWith('po-'))) {
      final bersih =
          _pecahCtrls[k]!.text.replaceAll(RegExp(r'[^0-9.]'), '');
      if (bersih != _pecahCtrls[k]!.text) _pecahCtrls[k]!.text = bersih;
    }
    for (final k in _chainCtrls.keys.where((k) => k.startsWith('po-'))) {
      final bersih =
          _chainCtrls[k]!.text.replaceAll(RegExp(r'[^0-9.]'), '');
      if (bersih != _chainCtrls[k]!.text) _chainCtrls[k]!.text = bersih;
    }
  }

  void _riwKePOLangsung(int index, {bool bukaPO = true}) {
    if (index < 0 || index >= steps.length) return;
    final st = steps[index];
    final nama = _namaDariStep(st);
    final harga = ((st['harga'] as num?)?.toDouble() ?? 0).round();
    final qty = ((st['qty'] as num?)?.toDouble() ?? 0);
    final satuan = '${st['satuan'] ?? ''}';
    final step = '${st['rumus'] ?? st['item'] ?? ''}';
    final lama = _bacaBarisPO();
    final pecahSatuanCek = double.tryParse(
            (_pecahCtrls['step-$index-satuanHarga']?.text ?? '')
                .replaceAll(RegExp(r'[^0-9.]'), '')) ??
        0;
    final pecahUnitCek = double.tryParse(
            (_pecahCtrls['step-$index-unit']?.text ?? '')
                .replaceAll(RegExp(r'[^0-9.]'), '')) ??
        0;
    final idxSama = lama.indexWhere((m) =>
        '${m['nama']}'.trim().toLowerCase() == nama.trim().toLowerCase() &&
        ((m['harga'] as num?)?.toDouble() ?? 0) == harga.toDouble());
    if (idxSama >= 0) {
      lama[idxSama]['qty'] =
          ((lama[idxSama]['qty'] as num?)?.toDouble() ?? 0) + qty;
    } else {
      lama.add({
        'nama': nama,
        'harga': harga.toDouble(),
        'satuan': satuan,
        'qty': qty,
        'step': step,
        'jumlah': qty * harga,
        'tipeHarga': 'SATUAN',
      });
    }
    _tulisUlangPO(lama);
    // Step yang punya chain: salin rantai step ke baris PO baru, supaya
    // hasil step (dengan chain) tidak hilang saat step masuk PO.
    // Kalau step bergabung ke baris lama (idxSama >= 0), chain tidak
    // disalin karena chain akan berlaku untuk seluruh qty gabungan.
    if (idxSama < 0) {
      final idxBaru = lama.length - 1;
      final chainStep = (st['chain'] as List?) ?? [];
      if (chainStep.isNotEmpty) {
        final salinan = <Map<String, dynamic>>[];
        for (var j = 0; j < chainStep.length; j++) {
          final m = chainStep[j] as Map;
          final angka = (m['angka'] as num?)?.toDouble() ?? 0;
          // V20: bawa flag 'user' dari chain step supaya tidak kena dedup.
          // FIX REVIEW V26 (2.3): beri provenance saat menyalin. Chain
          // 'x qty' dari step DITANDAI 'qtyDup' supaya dedup tahu ia
          // duplikat; chain step lain ditandai 'step' supaya TIDAK
          // pernah didedup hanya karena angkanya sama dengan qty.
          final opsSalin = '${m['ops'] ?? 'x'}';
          final sourceSalin = (opsSalin == 'x' && angka == qty)
              ? 'qtyDup'
              : ((opsSalin == 'x' || opsSalin == '÷') &&
                      pecahUnitCek > 0 &&
                      angka == pecahUnitCek)
                  ? 'pecahDup'
                  : 'step';
          salinan.add({
            'ops': opsSalin,
            'angka': angka,
            'user': m['user'] == true,
            'source': sourceSalin,
          });
          _chainCtrls['po-$idxBaru-chain-$j']?.dispose();
          _chainCtrls['po-$idxBaru-chain-$j'] =
              TextEditingController(text: '$angka');
        }
        _poChain[idxBaru] = salinan;
      }
    }
    if (idxSama < 0 && pecahSatuanCek > 0 && pecahUnitCek > 0) {
      final idxBaru = lama.length - 1;
      String teksAngka(double v) =>
          v % 1 == 0 ? v.toInt().toString() : v.toString();
      _pecahCtrls['po-$idxBaru-satuanHarga']?.dispose();
      _pecahCtrls['po-$idxBaru-unit']?.dispose();
      _pecahCtrls['po-$idxBaru-satuanHarga'] =
          TextEditingController(text: teksAngka(pecahSatuanCek));
      _pecahCtrls['po-$idxBaru-unit'] =
          TextEditingController(text: teksAngka(pecahUnitCek));
      _satuanBaseline['po-$idxBaru-satuanHarga'] = pecahSatuanCek;
      _opPecah['po-$idxBaru-op'] = _opPecah['step-$index-op'] ?? 'x';
    }
    _disposeMapCtrls(_poCtrls);
    for (var i = 0; i < lama.length; i++) {
      _poCtrls['$i-nama'] = TextEditingController(text: '${lama[i]['nama']}');
      _poCtrls['$i-harga'] = TextEditingController(
          text: '${(lama[i]['harga'] as num?)?.round() ?? 0}');
      _poCtrls['$i-satuan'] =
          TextEditingController(text: '${lama[i]['satuan'] ?? ''}');
      _poCtrls['$i-qty'] = TextEditingController(text: '${lama[i]['qty']}');
      _poCtrls['$i-step'] =
          TextEditingController(text: '${lama[i]['step'] ?? ''}');
    }
    if (bukaPO) {
      setState(() {
        _tombolKuningAktif = '';
        poTerbuka = true;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$nama masuk PO - ${_nomorPO()}')));
    }
  }

  // PO tersimpan tidak menyimpan chain, jadi saat memuat PO lain,
  // chain baris PO lama harus dibersihkan supaya tidak nempel ke PO baru.
  // (Beda dengan _commitSemuaBarisPO / _riwKePOLangsung yang wajib
  // mempertahankan chain baris PO yang sedang aktif.)
  void _bersihkanChainPO() {
    _poChain.clear();
    final keys =
        _chainCtrls.keys.where((k) => k.startsWith('po-')).toList();
    for (final k in keys) {
      _chainCtrls.remove(k)?.dispose();
    }
  }

  // ATURAN PO BARU (V10, V22) — pagination < PO n/m > = PEMILIH PO
  // antar PO tersimpan. < dari PO baru -> PO tersimpan terakhir.
  // V22: > dari PO terakhir DIAM di PO terakhir — tidak ada lagi tombol
  // / jalan "buka PO baru". PO baru lahir dari tap LS lalu = (pola 1).
  // V12: chip + PO Baru JADI tombol besar + di baris chip PO.
  // Fungsinya tambah barang di nomor PO yang aktif (buka LS),
  // BUKAN bikin PO baru. PO baru tetap lewat LS -> M+ -> =.
  void _siapkanPOBaru() {
    _simpanEditRevisiKeArsipInMemory();
    setState(() {
      _tulisUlangPO([]);
      _bersihkanChainPO();
      _disposeMapCtrls(_poCtrls);
      _poTerbukaIndex = -1;
      _poRevisi = false;
      _tambahKePoRevisi = false;
      _tambahKePoIndex = -1;
      _habisMPlus = false;
      _poPernahMPlus = false;
      _poDicek = false;
        var maxNomor = 0;
      for (final pp in _poTersimpan) {
        final n = (pp['nomorInt'] as num?)?.toInt() ?? 0;
        if (n > maxNomor) maxNomor = n;
      }
      _poNomor = maxNomor + 1;
      _pelangganC.clear();
      _nomorWAC.clear();
      // SEGEL: PO baru = garam + tanggal baru.
      _garamAktif = '';
      _tanggalAktif = null;
    });
  }

  void _poSebelumnya() {
    if (_poTersimpan.isEmpty) return;
    if (_poTerbukaIndex < 0) {
      _poKeIndex(_poTersimpan.length - 1); // Dari PO baru -> PO terakhir.
    } else if (_poTerbukaIndex > 0) {
      _poKeIndex(_poTerbukaIndex - 1);
    }
  }

  void _poBerikutnya() {
    if (_poTerbukaIndex < 0) return; // Sudah di slot PO baru (paling baru).
    if (_poTerbukaIndex < _poTersimpan.length - 1) {
      _poKeIndex(_poTerbukaIndex + 1);
    }
    // V22: dari PO terakhir, > TIDAK lagi membuka slot PO baru.
    // PO baru tidak punya tombol — lahir dari tap LS (pola 1).
    // Diam di PO terakhir supaya tidak ada PO kosong yang kebuka diam-diam.
  }

  // V20: kembalikan chain PO yang tersimpan (dari _bacaBarisPO ->
  // _simpanPO). Dulu _poKeIndex/_muatPO hanya _bersihkanChainPO() tanpa
  // memulihkan, jadi chainstep hilang tiap ganti/buka PO. PO lama dari DB
  // yang belum punya 'chain' -> [] (tetap hilang, tidak error).
  void _pulihkanChainPO(List<Map<String, dynamic>> items) {
    for (var i = 0; i < items.length; i++) {
      final ch = (items[i]['chain'] as List?) ?? [];
      if (ch.isEmpty) continue;
      final salinan = <Map<String, dynamic>>[];
      for (var j = 0; j < ch.length; j++) {
        final m = ch[j] as Map;
        final angka = (m['angka'] as num?)?.toDouble() ?? 0;
        salinan.add({
          'ops': '${m['ops'] ?? 'x'}',
          'angka': angka,
          'user': m['user'] == true,
          // FIX REVIEW V26 (2.3): provenance ikut dipulihkan, kalau
          // tidak dedup kehilangan jejaknya sesudah restart.
          'source': m['source']?.toString() ?? '',
        });
        _chainCtrls['po-$i-chain-$j']?.dispose();
        _chainCtrls['po-$i-chain-$j'] =
            TextEditingController(text: '$angka');
      }
      _poChain[i] = salinan;
    }
  }

  // FIX REVIEW V26 (1.7): sebelum pindah, simpan dulu edit revisi
  // yang belum masuk DB ke arsip in-memory. Dulu chevron / LS
  // langsung menimpa PO yang terbuka dan edit itu hilang diam-diam.
  void _simpanEditRevisiKeArsipInMemory() {
    if (!_poRevisi) return;
    // FIX CPS PO poin 3: nama/WA yang baru diketik jangan menunggu
    // debounce kalau pengguna langsung pindah PO / klik LS — simpan
    // sekarang (snapshot diambil sebelum field ditimpa).
    _timerSimpanPelanggan?.cancel();
    _simpanPelangganKePOAktif();
    if (_poTerbukaIndex < 0 ||
        _poTerbukaIndex >= _poTersimpan.length) {
      return;
    }
    _commitSemuaBarisPO();
    final bacaLama = _bacaBarisPO();
    if (bacaLama.isEmpty) return;
    _poTersimpan[_poTerbukaIndex]['items'] = bacaLama;
    _poTersimpan[_poTerbukaIndex]['pelanggan'] =
        _pelangganC.text.trim();
    _poTersimpan[_poTerbukaIndex]['nomorWA'] =
        _nomorWAC.text.trim();
    _poTersimpan[_poTerbukaIndex]['total'] = bacaLama.fold<double>(
        0, (a, m) => a + ((m['jumlah'] as num?)?.toDouble() ?? 0));
    // SEGEL: isi berubah -> segel lama tidak cocok lagi. Hitung ulang
    // dari map yang baru, supaya Preview sesudah pindah PO tidak kena
    // papan merah padahal editnya lewat aplikasi sendiri.
    _poTersimpan[_poTerbukaIndex]['segel'] =
        _poOrderDariMap(_poTersimpan[_poTerbukaIndex]).segel;
  }

  void _poKeIndex(int idx) {
    if (idx < 0 || idx >= _poTersimpan.length) return;
    _simpanEditRevisiKeArsipInMemory();
    final po = _poTersimpan[idx];
    final items = (po['items'] as List)
        .map((e) => {
              'nama': e['nama'] ?? '',
              'harga': (e['harga'] as num?)?.toDouble() ?? 0,
              'satuan': e['satuan'] ?? '',
              'qty': (e['qty'] as num?)?.toDouble() ?? 0,
              'step': e['step'] ?? '',
              'jumlah': (e['jumlah'] as num?)?.toDouble() ?? 0,
              'chain': (e['chain'] as List?) ?? [],
            })
        .toList();
    // V20: bersihkan state pecah PO lama — tanpa ini, [Harga]/[Angka
    // Satuan] PO sebelumnya nempel ke PO yang baru dibuka (putIfAbsent
    // mempertahankan controller lama). Sesudah dibersihkan, baris baru
    // dibuat dari default V20: [Harga] = harga tersimpan, Angka Satuan = 1.
    _bersihkanSemuaStatePecah('po');
    _tulisUlangPO(items);
    _bersihkanChainPO();
    // V20: kembalikan chain yang tersimpan per baris.
    _pulihkanChainPO(items);
    _disposeMapCtrls(_poCtrls);
    for (var i = 0; i < items.length; i++) {
      _poCtrls['$i-nama'] = TextEditingController(text: '${items[i]['nama']}');
      _poCtrls['$i-harga'] = TextEditingController(
          text: '${(items[i]['harga'] as num?)?.round() ?? 0}');
      _poCtrls['$i-satuan'] =
          TextEditingController(text: '${items[i]['satuan'] ?? ''}');
      _poCtrls['$i-qty'] = TextEditingController(text: '${items[i]['qty']}');
      _poCtrls['$i-step'] =
          TextEditingController(text: '${items[i]['step'] ?? ''}');
    }
    setState(() {
      _poTerbukaIndex = idx;
      _poNomor = (po['nomorInt'] as int?) ?? _poNomor;
      _pelangganC.text = _namaPelangganBersih(po['pelanggan']);
      _nomorWAC.text = '${po['nomorWA'] ?? ''}';
      // SEGEL: pulihkan garam + tanggal PO ini, supaya _poOrderAktif
      // menghitung segel yang sama dengan yang tersimpan.
      _garamAktif = '${po['kodeAcak'] ?? ''}';
      _tanggalAktif = po['tanggal'] == null
          ? null
          : DateTime.tryParse('${po['tanggal']}');
      _poRevisi = true;
      _tambahKePoRevisi = false;
      _tambahKePoIndex = -1;
      _habisMPlus = false;
      _poPernahMPlus = false;
      // FIX V10: centang hijau = status PO yang DIPILIH. Sebelumnya
      // _poDicek tidak dimuat di sini, jadi badge 'Sudah dicek' dan
      // ikon centang tidak pernah mengikuti PO yang dipilih pagination.
      _poDicek = (po['dicek'] as bool?) ?? false;
        poTerbuka = true;
    });
  }

  // V19 — ikon save hijau sekarang MENYIMPAN PO baru juga (bukan cuma
  // update revisi). Tap ganda aman: _simpanPO sudah dedupe pakai nomorInt,
  // jadi tap save 2x / save lalu = tidak bikin 2 chip nomor sama.
  // Cara utama tetap: LS -> M+ iterasi -> = (otomatis, tanpa tap save).
  Future<void> _simpanCepatDariNomorPO() async {
    await _simpanPO();
  }

  // V19: cari index PO yang mau di-update saat revisi. _poTerbukaIndex bisa
  // bergeser kalau ada PO yang dihapus -> verifikasi nomorInt-nya; kalau
  // tidak cocok, cari pakai nomorInt. Tanpa ini, update bisa kena PO lain
  // dan nomor yang sama tersimpan 2x (2 chip nomor sama).
  // FIX REVIEW V26 (1.8): dbId PO yang sedang direvisi, atau null
  // kalau yang terbuka bukan revisi. Disimpan di draf supaya restart
  // tidak mengubah draf revisi jadi PO baru (duplikat).
  int? _dbIdRevisiAktif() {
    if (!_poRevisi) return null;
    final idx = _idxPoRevisi();
    if (idx < 0) return null;
    return _poTersimpan[idx]['dbId'] as int?;
  }

  int _idxPoRevisi() {
    var idx = (_poTerbukaIndex >= 0 && _poTerbukaIndex < _poTersimpan.length)
        ? _poTerbukaIndex
        : -1;
    if (idx >= 0 && _poTersimpan[idx]['nomorInt'] != _poNomor) idx = -1;
    if (idx < 0) {
      idx = _poTersimpan.indexWhere((pp) => pp['nomorInt'] == _poNomor);
    }
    return idx;
  }

  // FIX REVIEW V26 (1.5): kembalikan bool supaya pemanggil
  // (_akhiriSatuPO) tidak menampilkan 'PO selesai' saat tulis gagal.
  Future<bool> _simpanPO() async {
    final messenger = ScaffoldMessenger.of(context);
    _commitSemuaBarisPO();
    final data = _bacaBarisPO();
    if (data.isEmpty) {
      messenger.showSnackBar(
          const SnackBar(content: Text('PO kosong, isi dulu 1 baris.')));
      return false;
    }
    // V19 DEDUPE: nomor ini sudah ada di arsip (tap save 2x / = 2x /
    // _poNomor basi) -> anggap revisi, UPDATE entri itu, jangan tambah duplikat.
    if (!_poRevisi) {
      final idxAda =
          _poTersimpan.indexWhere((pp) => pp['nomorInt'] == _poNomor);
      if (idxAda >= 0) {
        _poRevisi = true;
        _poTerbukaIndex = idxAda;
      }
    }
    final pelanggan = _namaPelangganBersih(_pelangganC.text);
    final nomorWA = _nomorWAC.text.trim();
    final total = data.fold<double>(
        0, (a, m) => a + ((m['jumlah'] as num?)?.toDouble() ?? 0));
    final nomorSimpan = _nomorPO();
    // SEGEL: tanggal + garam + segel diambil dari _poOrderAktif (SEKALI
    // per PO, stabil). JANGAN pakai DateTime.now() di sini — tanggal yang
    // berubah bikin segel yang tersimpan tidak cocok dengan isi.
    final poSegel = _poOrderAktif();
    final tanggalSimpan = poSegel.tanggal.toIso8601String();
    // FIX REVIEW V26 (3): simpan pecah yang sebenarnya, bukan 1 / 'x'
    // untuk semua baris. Pecah diambil dari controller baris itu.
    final itemsDB = data.asMap().entries.map((en) {
      final i = en.key;
      final m = en.value;
      final satuanAngka = double.tryParse(
              (_pecahCtrls['po-$i-unit']?.text ?? '')
                  .replaceAll(RegExp(r'[^0-9.]'), '')) ??
          1;
      return {
        'item':
            "${m['nama']} : ${formatHasil(((m['qty'] as num?)?.toDouble() ?? 0))} x ${formatRupiah(((m['harga'] as num?)?.toDouble() ?? 0).round())} = ${formatRupiah(((m['jumlah'] as num?)?.toDouble() ?? 0).round())}",
        'rumus': m['step'] ?? '',
        'namaBarang': m['nama'] ?? '',
        'hargaAcuan': m['harga'],
        'satuanAngka': satuanAngka <= 0 ? 1 : satuanAngka,
        'opSatuan': _opPecah['po-$i-op'] ?? 'x',
        'harga': m['harga'],
        'qty': m['qty'],
        'jumlah': m['jumlah'],
        'satuan': m['satuan'] ?? '',
        // V20: chain ikut ke DB (kalau layer DB menyimpan items
        // sebagai JSON, chain selamat dari restart; kalau tidak,
        // kunci ekstra ini diabaikan — tidak merusak apa-apa).
        'chain': m['chain'] ?? [],
      };
    }).toList();
    // FIX REVIEW V26 (1.5 + 1.6): gagal tulis DB tidak lagi tampil
    // "tersimpan". Revisi yang kehilangan dbId-nya (misal arsip
    // terhapus) tidak lagi jadi PO in-memory tanpa DB: ia jatuh ke
    // simpanPoBaru dan dianggap PO baru.
    int? dbId;
    var dbGagal = false;
    if (_poRevisi) {
      final idx = _idxPoRevisi(); // V19: terverifikasi nomorInt
      dbId = idx >= 0 ? _poTersimpan[idx]['dbId'] as int? : null;
      if (dbId != null) {
        try {
          await _db.updatePo(
            id: dbId,
            tanggal: tanggalSimpan,
            pelanggan: pelanggan,
            nomorWA: nomorWA,
            dicek: _poDicek,
            total: total,
            items: itemsDB,
            // SEGEL: segel ikut tersimpan (butuh po_database v11).
            kodeAcak: poSegel.kodeAcak,
            segel: poSegel.segel,
          );
        } catch (_) {
          dbGagal = true;
        }
      }
    }
    if (!_poRevisi || dbId == null) {
      // Revisi tanpa dbId (1.6) jatuh ke sini dan dianggap PO baru.
      if (_poRevisi) _poRevisi = false;
      try {
        dbId = await _db.simpanPoBaru(
          nomor: nomorSimpan,
          tanggal: tanggalSimpan,
          pelanggan: pelanggan,
          nomorWA: nomorWA,
          dicek: _poDicek,
          total: total,
          items: itemsDB,
          // SEGEL: segel ikut tersimpan (butuh po_database v11).
          kodeAcak: poSegel.kodeAcak,
          segel: poSegel.segel,
        );
      } catch (_) {
        dbGagal = true;
      }
    }
    if (dbGagal) {
      messenger.showSnackBar(
        const SnackBar(
            content: Text('GAGAL menyimpan PO — database tidak bisa '
                'ditulis. PO tidak ditambahkan ke arsip, coba lagi.')),
      );
      return false;
    }
    if (pelanggan.isNotEmpty) {
      try {
        await ref.read(customerProvider.notifier).tambah(
              Customer(
                id: nomorWA.isNotEmpty ? nomorWA : pelanggan,
                namaOrang: pelanggan,
                nomorWA: nomorWA,
              ),
            );
      } catch (_) {}
    }
    if (!mounted) return false;
    setState(() {
      if (_poRevisi) {
        final idx = _idxPoRevisi(); // V19: terverifikasi nomorInt
        final tanggalLama = idx >= 0
            ? '${_poTersimpan[idx]['tanggal'] ?? tanggalSimpan}'
            : tanggalSimpan;
        final isi = {
          'nomorInt': _poNomor,
          'nomor': nomorSimpan,
          'tanggal': tanggalLama,
          'pelanggan': pelanggan,
          'items': data,
          'total': total,
          'dicek': _poDicek,
          'nomorWA': nomorWA,
          'dbId': dbId,
          // SEGEL: segel ikut ke arsip in-memory.
          'kodeAcak': poSegel.kodeAcak,
          'segel': poSegel.segel,
        };
        if (idx >= 0) {
          _poTersimpan[idx] = isi;
        } else {
          _poTersimpan.add(isi);
        }
      } else {
        _poTersimpan.add({
          'nomorInt': _poNomor,
          'nomor': nomorSimpan,
          'tanggal': tanggalSimpan,
          'pelanggan': pelanggan,
          'items': data,
          'total': total,
          'dicek': _poDicek,
          'nomorWA': nomorWA,
          'dbId': dbId,
          // SEGEL: segel ikut ke arsip in-memory.
          'kodeAcak': poSegel.kodeAcak,
          'segel': poSegel.segel,
        });
        _poNomor++;
      }
      _tulisUlangPO([]);
        _pelangganC.clear();
      _nomorWAC.clear();
      _poDicek = false;
      _poRevisi = false;
      _tambahKePoRevisi = false;
      _tambahKePoIndex = -1;
      _habisMPlus = false;
      _poPernahMPlus = false;
      _poBarisDiedit = -1;
      _sembunyiSaranPelanggan = false;
      // SEGEL: PO sudah tersimpan, PO berikutnya dapat garam + tanggal baru.
      _garamAktif = '';
      _tanggalAktif = null;
      _resetKeyboard();
    });
    await PoHomescreenSync.simpan(_poTersimpan);
    messenger.showSnackBar(
        SnackBar(content: Text('PO $nomorSimpan tersimpan untuk ${pelanggan.isEmpty ? 'Tanpa Nama' : pelanggan}.')));
    return true;
  }

  void _muatPO(Map<String, dynamic> p) {
    // FIX KASTAMER: semua pintu wajib simpan dulu. Tap edit arsip /
    // widget tidak boleh menimpa nama yang baru diketik di PO asal.
    // PO tujuan sama dengan PO aktif (Edit PO CPS) tidak di-flush,
    // supaya baris hasil gabungan tidak tertimpa baris layar lama.
    final idxAktif = _poRevisi ? _idxPoRevisi() : -1;
    final dbIdAktif =
        idxAktif >= 0 ? _poTersimpan[idxAktif]['dbId'] : null;
    if (_poRevisi && dbIdAktif != p['dbId']) {
      _simpanEditRevisiKeArsipInMemory();
    }
    final items = (p['items'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    setState(() {
      // V20: bersihkan state pecah PO lama (lihat _poKeIndex).
      _bersihkanSemuaStatePecah('po');
      _tulisUlangPO(items);
      _bersihkanChainPO();
      // V20: kembalikan chain yang tersimpan per baris.
      _pulihkanChainPO(items);
      _disposeMapCtrls(_poCtrls);
      _tipeHargaPO = {};
      for (var i = 0; i < items.length; i++) {
        final m = items[i];
        _poCtrls['$i-nama'] = TextEditingController(text: '${m['nama'] ?? ''}');
        _poCtrls['$i-harga'] = TextEditingController(
            text: '${((m['harga'] as num?)?.toDouble() ?? 0).round()}');
        _poCtrls['$i-satuan'] =
            TextEditingController(text: '${m['satuan'] ?? ''}');
        _poCtrls['$i-qty'] = TextEditingController(
            text: '${((m['qty'] as num?)?.toDouble() ?? 0)}');
        _poCtrls['$i-step'] =
            TextEditingController(text: '${m['step'] ?? ''}');
        _tipeHargaPO[i] = '${m['tipeHarga'] ?? 'SATUAN'}';
      }
      _poNomor = (p['nomorInt'] as int?) ?? _poNomor;
      _pelangganC.text = _namaPelangganBersih(p['pelanggan']);
      _nomorWAC.text = '${p['nomorWA'] ?? ''}';
      // SEGEL: pulihkan garam + tanggal PO ini (sama seperti _poKeIndex).
      _garamAktif = '${p['kodeAcak'] ?? ''}';
      _tanggalAktif = p['tanggal'] == null
          ? null
          : DateTime.tryParse('${p['tanggal']}');
      _poDicek = (p['dicek'] as bool?) ?? false;
      // FIX REVIEW V26 (2.9): _muatPO dulu tidak mengatur
      // _poTerbukaIndex, jadi chevron / chip / _idxPoRevisi menunjuk
      // PO yang salah sesudah buka arsip dari daftar.
      _poTerbukaIndex =
          _poTersimpan.indexWhere((pp) => pp['dbId'] == p['dbId']);
      _poRevisi = true;
      _tambahKePoRevisi = false;
      _tambahKePoIndex = -1;
      _habisMPlus = false;
      _poPernahMPlus = false;
        _tombolKuningAktif = '';
      poTerbuka = true;
      _resetKeyboard();
    });
  }

  void _logKePO(int i) {
    _commitBarisStep(i);
    _riwKePOLangsung(i, bukaPO: false);
    _habisMPlus = true;
    _poPernahMPlus = true;
  }

  // ============ FIX CPS (chat ini, point 6-7 + lingkaran hitam) ============
  // CPS -> RIW draf -> 2 opsi (Edit PO / Buat PO), dan RIW -> PO dropdown.
  // Semua baris yang masuk PO memakai item PO dengan bentuk yang SAMA
  // seperti baris PO tersimpan: nama, harga, satuan, qty, step, jumlah,
  // tipeHarga, chain, opPecah.

  // FIX CPS V2 (2026-12-09): Urai TIDAK lagi memasukkan baris ke
  // steps (CEK/RIW). Dulu _cpsMasukRiw() bikin panel pindah ke CEK dan
  // total CEK ikut ketambah. Sekarang baris CPS cuma tinggal di _cpsBaris,
  // lalu SEMUA baris sekaligus masuk PO lewat tombol Buat PO / Edit PO.

  // Baris CPS -> item PO (bentuk sama dengan baris PO tersimpan).
  List<Map<String, dynamic>> _itemPoDariCps() {
    return _cpsBaris.map((r) {
      // CPS LAMBANG: varian masuk nama PO dengan format lama
      // NamaBarang=>varian, POT masuk chain seperti step POT biasa.
      final namaDasar = '${r['nama']}';
      final varian = '${r['varian'] ?? ''}'.trim();
      final nama = varian.isEmpty ? namaDasar : '$namaDasar=>$varian';
      final qty = (r['qty'] as num?)?.toDouble() ?? 0;
      final harga = (r['harga'] as num?)?.toDouble() ?? 0;
      final pot = (r['pot'] as num?)?.toDouble() ?? 0;
      final chain = <Map<String, dynamic>>[
        if (pot != 0) {'ops': 'POT', 'angka': pot},
      ];
      final jumlah = _hitungChain(harga, qty, chain);
      return {
        'nama': nama,
        'harga': harga,
        'satuan': '${r['satuan'] ?? ''}',
        'qty': qty,
        'step':
            '$nama : ${formatHasil(qty)} x ${formatRupiah(harga.round())} = ${formatRupiah(jumlah.round())}',
        'jumlah': jumlah,
        'tipeHarga': 'SATUAN',
        'chain': chain,
        'opPecah': 'x',
      };
    }).toList();
  }

  // Satu baris RIW (step) -> item PO. Chain ikut disalin supaya hasil
  // step (dengan chain x / ÷ / + / - / POT) tidak hilang saat masuk PO.
  List<Map<String, dynamic>> _itemPoDariStep(int i) {
    if (i < 0 || i >= steps.length) return [];
    final st = steps[i];
    final nama = _namaDariStep(st);
    final harga = ((st['harga'] as num?)?.toDouble() ?? 0);
    final qty = ((st['qty'] as num?)?.toDouble() ?? 0);
    final jumlah = ((st['jumlah'] as num?)?.toDouble() ?? qty * harga);
    final chainStep = (st['chain'] as List?) ?? [];
    return [
      {
        'nama': nama,
        'harga': harga,
        'satuan': '${st['satuan'] ?? ''}',
        'qty': qty,
        'step': '${st['rumus'] ?? st['item'] ?? ''}',
        'jumlah': jumlah,
        'tipeHarga': 'SATUAN',
        'chain': chainStep
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList(),
        'opPecah': st['opPecah'] ?? 'x',
      }
    ];
  }

  // Item PO -> bentuk DB (sama seperti mapping simpan PO yang sudah ada).
  List<Map<String, dynamic>> _itemsDbDariPoItems(
      List<Map<String, dynamic>> items) {
    return items.map((m) {
      final qty = ((m['qty'] as num?)?.toDouble() ?? 0);
      final harga = ((m['harga'] as num?)?.toDouble() ?? 0);
      final jumlah = ((m['jumlah'] as num?)?.toDouble() ?? qty * harga);
      return {
        'item':
            "${m['nama']} : ${formatHasil(qty)} x ${formatRupiah(harga.round())} = ${formatRupiah(jumlah.round())}",
        'rumus': m['step'] ?? '',
        'namaBarang': m['nama'] ?? '',
        'hargaAcuan': harga,
        'satuanAngka': 1,
        'opSatuan': 'x',
        'harga': harga,
        'qty': qty,
        'jumlah': jumlah,
        'satuan': m['satuan'] ?? '',
        'chain': m['chain'] ?? [],
      };
    }).toList();
  }

  // Dialog pilih nomor PO untuk Edit PO. Null = batal / belum ada PO.
  Future<int?> _pilihNomorPo() async {
    if (_poTersimpan.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Belum ada PO tersimpan — pakai Buat PO.')));
      return null;
    }
    return showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit PO — pilih nomor PO'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: _poTersimpan.length,
            itemBuilder: (_, i) {
              final pp = _poTersimpan[i];
              return ListTile(
                title: Text('${pp['nomor'] ?? ''}'),
                subtitle: Text(
                    '${pp['pelanggan'] ?? ''} • ${formatRupiah(((pp['total'] as num?)?.toDouble() ?? 0).round())}'),
                onTap: () => Navigator.of(ctx).pop(i),
              );
            },
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Batal')),
        ],
      ),
    );
  }

  // Buat PO baru dari daftar item. Sama fungsinya seperti LS, iterasi
  // M+, akhiri dengan = : nomor PO iterasi, PO tersimpan, panel PO
  // terbuka di PO baru. False = gagal tulis DB (item tidak jadi PO).
  Future<bool> _buatPoBaruDariItems(
      List<Map<String, dynamic>> items) async {
    if (items.isEmpty) return false;
    // FIX CPS PO (2026-12-18 poin 2): Buat PO SELALU nomor baru.
    // Dulu kalau nomor aktif sudah ada di arsip, baris diam-diam
    // ditambahkan ke PO lama itu. Menambah ke PO lama hanya lewat
    // Edit PO yang dipilih pengguna sendiri.
    var maxNomor = 0;
    for (final pp in _poTersimpan) {
      final n = (pp['nomorInt'] as num?)?.toInt() ?? 0;
      if (n > maxNomor) maxNomor = n;
    }
    final nomorInt = _poNomor > maxNomor ? _poNomor : maxNomor + 1;
    final nomor = 'B.W - ${nomorInt.toString().padLeft(6, '0')}B.I';
    final tanggal = DateTime.now().toIso8601String();
    final pelanggan = _namaPelangganBersih(_pelangganC.text);
    final nomorWA = _nomorWAC.text.trim();
    final total = items.fold<double>(
        0, (a, m) => a + ((m['jumlah'] as num?)?.toDouble() ?? 0));
    // SEGEL: garam + segel untuk PO baru ini (dihitung dari isi yang
    // sama persis dengan yang disimpan).
    final garamBaru = acakGaram();
    final segelBaru = _poOrderDariMap(<String, dynamic>{
      'nomor': nomor,
      'tanggal': tanggal,
      'pelanggan': pelanggan,
      'nomorWA': nomorWA,
      'items': items,
      'kodeAcak': garamBaru,
    }).segel;
    int? dbId;
    try {
      dbId = await _db.simpanPoBaru(
        nomor: nomor,
        tanggal: tanggal,
        pelanggan: pelanggan,
        nomorWA: nomorWA,
        dicek: false,
        total: total,
        items: _itemsDbDariPoItems(items),
        // SEGEL: segel ikut tersimpan (butuh po_database v11).
        kodeAcak: garamBaru,
        segel: segelBaru,
      );
    } catch (_) {
      dbId = null;
    }
    if (dbId == null || !mounted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('GAGAL membuat PO — database tidak bisa ditulis.')));
      }
      return false;
    }
    final poBaru = <String, dynamic>{
      'nomorInt': nomorInt,
      'nomor': nomor,
      'tanggal': tanggal,
      'pelanggan': pelanggan,
      'items': items.map((e) => Map<String, dynamic>.from(e)).toList(),
      'total': total,
      'dicek': false,
      'nomorWA': nomorWA,
      'dbId': dbId,
      // SEGEL: segel ikut ke arsip in-memory.
      'kodeAcak': garamBaru,
      'segel': segelBaru,
    };
    setState(() {
      _poTersimpan.add(poBaru);
    });
    // FIX CPS PO (2026-12-18 poin 1): buka PO baru ini sebagai PO
    // aktif sesungguhnya (baris, chain, nomor, pelanggan, garam,
    // tanggal dimuat; status revisi). Dulu hanya index yang digeser
    // dan nomor dinaikkan, jadi layar masih baris lama/kosong dan
    // nama customer yang diisi sesudahnya tidak menempel ke PO ini.
    _muatPO(poBaru);
    try {
      await PoHomescreenSync.simpan(_poTersimpan);
    } catch (_) {}
    if (pelanggan.isNotEmpty) {
      try {
        await ref.read(customerProvider.notifier).tambah(Customer(
              id: '',
              namaOrang: pelanggan,
              nomorWA: nomorWA,
              alamat: _alamatC.text.trim(),
            ));
      } catch (_) {}
    }
    // FIX LINT V33: cek mounted lagi sebelum pakai context sesudah await.
    if (!mounted) return true;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('PO $nomor dibuat (${items.length} baris).')));
    return true;
  }

  // Tambahkan item ke PO tersimpan yang sudah ada (Edit PO).
  // False = gagal tulis DB (item tidak ditambahkan).
  Future<bool> _tambahItemsKePo(
      int idx, List<Map<String, dynamic>> items) async {
    if (idx < 0 || idx >= _poTersimpan.length || items.isEmpty) return false;
    final po = _poTersimpan[idx];
    final lama = (po['items'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    lama.addAll(items.map((e) => Map<String, dynamic>.from(e)));
    final total = lama.fold<double>(
        0, (a, m) => a + ((m['jumlah'] as num?)?.toDouble() ?? 0));
    // SEGEL: isi berubah -> segel lama tidak cocok. Hitung ulang dari map
    // yang baru (garam + tanggal lama dipertahankan).
    final segelBaru = _poOrderDariMap(<String, dynamic>{
      ...po,
      'items': lama,
      'total': total,
    }).segel;
    final dbId = po['dbId'] as int?;
    var ok = false;
    if (dbId != null) {
      try {
        await _db.updatePo(
          id: dbId,
          tanggal: '${po['tanggal'] ?? ''}',
          pelanggan: '${po['pelanggan'] ?? ''}',
          nomorWA: '${po['nomorWA'] ?? ''}',
          dicek: po['dicek'] == true,
          total: total,
          items: _itemsDbDariPoItems(lama),
          // SEGEL: segel baru ikut tersimpan (butuh po_database v11).
          kodeAcak: '${po['kodeAcak'] ?? ''}',
          segel: segelBaru,
        );
        ok = true;
      } catch (_) {
        ok = false;
      }
    }
    if (!ok || !mounted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('GAGAL menambahkan ke PO — database tidak bisa '
                'ditulis.')));
      }
      return false;
    }
    setState(() {
      po['items'] = lama;
      po['total'] = total;
      po['segel'] = segelBaru;
    });
    // FIX CPS PO poin 1: muat PO tujuan sebagai PO aktif (baris hasil
    // gabungan, nomor, pelanggan) — bukan cuma geser index, supaya
    // layar/auto-save tidak menimpa isi PO ini dengan baris lama.
    _muatPO(po);
    try {
      await PoHomescreenSync.simpan(_poTersimpan);
    } catch (_) {}
    // FIX LINT V33: cek mounted lagi sebelum pakai context sesudah await.
    if (!mounted) return true;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${items.length} baris ditambahkan ke PO ${po['nomor']}.')));
    return true;
  }

  // CPS, lingkaran kuning: Edit PO — pilih nomor PO, tambahkan SEMUA
  // baris CPS ke nomor PO yang di-tap. Berhasil -> CPS dibersihkan.
  Future<void> _cpsEditPo() async {
    final idx = await _pilihNomorPo();
    if (idx == null) return;
    final ok = await _tambahItemsKePo(idx, _itemPoDariCps());
    if (ok && mounted) {
      setState(() {
        _cpsBaris = [];
        _cpsTempelC.clear();
      });
    }
  }

  // CPS, lingkaran hijau: Buat PO — auto jadikan PO baru.
  Future<void> _cpsBuatPoBaru() async {
    final ok = await _buatPoBaruDariItems(_itemPoDariCps());
    if (ok && mounted) {
      setState(() {
        _cpsBaris = [];
        _cpsTempelC.clear();
      });
    }
  }

  // RIW dropdown -> Buat PO: baris RIW ini jadi PO baru.
  Future<void> _riwBuatPoBaru(int i) async {
    _commitBarisStep(i);
    await _buatPoBaruDariItems(_itemPoDariStep(i));
    _habisMPlus = true;
    _poPernahMPlus = true;
  }

  // RIW dropdown -> Edit PO: pilih nomor PO, baris RIW ini ditambahkan.
  Future<void> _riwEditPo(int i) async {
    final idx = await _pilihNomorPo();
    if (idx == null) return;
    _commitBarisStep(i);
    await _tambahItemsKePo(idx, _itemPoDariStep(i));
    _habisMPlus = true;
    _poPernahMPlus = true;
  }

  // Point 6: tap [Nama Barang] di baris RIW -> buka LS -> pilih barang
  // -> pilih varian. Harga auto sinkron dengan varian yang dipilih,
  // qty tetap, satuan ikut varian, chain step tetap (tidak dihapus).
  // Persis seperti edit baris dari tambah barang: acuan LS ditulis ke
  // _acuanDariLS + _pecahCtrls + _satuanBaseline, lalu commit.
  Future<void> _pilihVarianUntukStep(int i) async {
    if (i < 0 || i >= steps.length) return;
    var query = '';
    final barang = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) {
          final q = query.toLowerCase();
          final hasil = daftarBarang.where((b) {
            if (q.isEmpty) return true;
            return '${b['nama']}'.toLowerCase().contains(q) ||
                '${b['kode']}'.toLowerCase().contains(q) ||
                '${b['kategori']}'.toLowerCase().contains(q);
          }).toList();
          return AlertDialog(
            title: const Text('Pilih barang (LS)'),
            content: SizedBox(
              width: double.maxFinite,
              height: 420,
              child: Column(
                children: [
                  TextField(
                    decoration: const InputDecoration(
                      hintText: 'Cari kode / nama / kategori...',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => setDialog(() => query = v),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.builder(
                      itemCount: hasil.length,
                      itemBuilder: (_, k) {
                        final b = hasil[k];
                        return ListTile(
                          title: Text('${b['nama']}'),
                          subtitle:
                              Text('${b['kode']} • ${b['kategori'] ?? ''}'),
                          onTap: () => Navigator.of(ctx).pop(b),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Batal')),
            ],
          );
        },
      ),
    );
    if (barang == null || !mounted) return;
    final entri = _entriVarianLS(barang);
    Map<String, dynamic>? pilihan;
    if (entri.isNotEmpty) {
      pilihan = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Pilih varian — ${barang['nama']}'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: entri.length,
              itemBuilder: (_, k) {
                final e = entri[k];
                return ListTile(
                  title: Text('${e['varian'] ?? ''} • ${e['satuan'] ?? ''}'),
                  subtitle: Text(
                      'Harga ${formatRupiah(((e['hargaVarian'] as num?)?.toDouble() ?? 0).round())} • isi ${e['isi']}'),
                  onTap: () => Navigator.of(ctx).pop(e),
                );
              },
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Batal')),
          ],
        ),
      );
      if (pilihan == null) return;
    }
    _commitBarisStep(i);
    setState(() {
      final namaDasar = '${barang['nama'] ?? ''}';
      final varian =
          pilihan == null ? '' : '${pilihan['varian'] ?? ''}'.trim();
      final namaBaru = varian.isEmpty ? namaDasar : '$namaDasar=>$varian';
      final hargaVarian = pilihan == null
          ? (double.tryParse('${barang['harga1'] ?? ''}'
                  .replaceAll(RegExp(r'[^0-9.]'), '')) ??
              0)
          : ((pilihan['hargaVarian'] as num?)?.toDouble() ?? 0);
      final isi =
          pilihan == null ? 0.0 : ((pilihan['isi'] as num?)?.toDouble() ?? 0);
      final op = pilihan == null ? 'x' : '${pilihan['op'] ?? 'x'}';
      final satuanBaru = pilihan == null
          ? '${barang['satuan'] ?? ''}'
          : '${pilihan['satuan'] ?? ''}';
      _stepCtrls['$i-nama']?.text = namaBaru;
      _stepCtrls['$i-harga']?.text = '${hargaVarian.round()}';
      _stepCtrls['$i-satuan']?.text = satuanBaru;
      if (hargaVarian > 0 && isi > 0) {
        _acuanDariLS['step-$i'] = {
          'hargaSatuan': hargaVarian,
          'angkaSatuan': isi,
          'op': op,
        };
        _opPecah['step-$i-op'] = op;
        _pecahCtrls['step-$i-satuanHarga']?.text = '${hargaVarian.round()}';
        _pecahCtrls['step-$i-unit']?.text =
            isi % 1 == 0 ? '${isi.toInt()}' : '$isi';
        _satuanBaseline['step-$i-satuanHarga'] = hargaVarian;
      }
    });
    _commitBarisStep(i);
  }

  // FIX (chat ini, lingkaran biru -> lingkaran hijau): tap IKON ganti
  // barang di kiri baris PO -> buka LS -> pilih nama barang -> pilih
  // varian/satuan tambahBarang -> baris PO ini diganti sesuai varian:
  //
  //   [Nama Barang]  = NamaBarang=>varian
  //   [Harga]        = harga varian (pecah satuanHarga)
  //   [Angka Satuan] = isi varian (pecah unit)
  //   [Satuan]       = satuan varian
  //   harga acuan    = _acuanDariOp(harga varian, isi, op) — inilah
  //                    harga baris yang dipakai _bacaBarisPO untuk
  //                    jumlah = harga x qty x chain.
  //
  // Yang SENGAJA TIDAK diganti: [Qty] (itu jumlah pesanan, bukan isi
  // varian) dan chain step (x / ÷ / + / - / POT tetap menempel).
  // Baris PO tidak lagi punya checkbox _poTerpilih — fungsinya sudah
  // diganti ikon ini. CEK / RIW tidak disentuh (tetap checkbox).
  Future<void> _pilihVarianUntukPo(int i) async {
    final n = ref.read(poProvider).items.length;
    if (i < 0 || i >= n) return;
    var query = '';
    final barang = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) {
          final q = query.toLowerCase();
          final hasil = daftarBarang.where((b) {
            if (q.isEmpty) return true;
            return '${b['nama']}'.toLowerCase().contains(q) ||
                '${b['kode']}'.toLowerCase().contains(q) ||
                '${b['kategori']}'.toLowerCase().contains(q);
          }).toList();
          return AlertDialog(
            title: const Text('Pilih barang (LS)'),
            content: SizedBox(
              width: double.maxFinite,
              height: 420,
              child: Column(
                children: [
                  TextField(
                    decoration: const InputDecoration(
                      hintText: 'Cari kode / nama / kategori...',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => setDialog(() => query = v),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.builder(
                      itemCount: hasil.length,
                      itemBuilder: (_, k) {
                        final b = hasil[k];
                        return ListTile(
                          title: Text('${b['nama']}'),
                          subtitle:
                              Text('${b['kode']} • ${b['kategori'] ?? ''}'),
                          onTap: () => Navigator.of(ctx).pop(b),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Batal')),
            ],
          );
        },
      ),
    );
    if (barang == null) return;
    // FIX (chat ini): cek mounted berdiri sendiri. Cek gabungan
    // 'barang == null || !mounted' tidak diakui lint sebagai
    // penjaga context -> use_build_context_synchronously.
    if (!mounted) return;
    final entri = _entriVarianLS(barang);
    Map<String, dynamic>? pilihan;
    if (entri.isNotEmpty) {
      // FIX (chat ini): context dipakai lagi sesudah await pertama,
      // jadi cek mounted berdiri sendiri tepat sebelum dialog ke-2.
      if (!mounted) return;
      pilihan = await showDialog<Map<String, dynamic>>(
        context: context, // ignore: use_build_context_synchronously
        builder: (ctx) => AlertDialog(
          title: Text('Pilih varian — ${barang['nama']}'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: entri.length,
              itemBuilder: (_, k) {
                final e = entri[k];
                return ListTile(
                  title: Text('${e['varian'] ?? ''} • ${e['satuan'] ?? ''}'),
                  subtitle: Text(
                      'Harga ${formatRupiah(((e['hargaVarian'] as num?)?.toDouble() ?? 0).round())} • isi ${e['isi']}'),
                  onTap: () => Navigator.of(ctx).pop(e),
                );
              },
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Batal')),
          ],
        ),
      );
      if (pilihan == null) return;
      if (!mounted) return;
    }
    setState(() {
      final namaDasar = '${barang['nama'] ?? ''}';
      final varian =
          pilihan == null ? '' : '${pilihan['varian'] ?? ''}'.trim();
      final namaBaru = varian.isEmpty ? namaDasar : '$namaDasar=>$varian';
      final hargaVarian = pilihan == null
          ? (double.tryParse('${barang['harga1'] ?? ''}'
                  .replaceAll(RegExp(r'[^0-9.]'), '')) ??
              0)
          : ((pilihan['hargaVarian'] as num?)?.toDouble() ?? 0);
      final isi =
          pilihan == null ? 0.0 : ((pilihan['isi'] as num?)?.toDouble() ?? 0);
      final op = pilihan == null ? 'x' : '${pilihan['op'] ?? 'x'}';
      final satuanBaru = pilihan == null
          ? '${barang['satuan'] ?? ''}'
          : '${pilihan['satuan'] ?? ''}';
      _poCtrls['$i-nama']?.text = namaBaru;
      _poCtrls['$i-satuan']?.text = satuanBaru;
      if (hargaVarian > 0 && isi > 0) {
        // Acuan LS untuk baris PO — persis pola baris step, hanya
        // tag-nya 'po-$i' (bukan 'step-$i').
        _acuanDariLS['po-$i'] = {
          'hargaSatuan': hargaVarian,
          'angkaSatuan': isi,
          'op': op,
        };
        _opPecah['po-$i-op'] = op;
        // Kotak [Harga] di baris = pecah satuanHarga, kotak
        // [Angka Satuan] = pecah unit (lihat _barisItem).
        _pecahCtrls['po-$i-satuanHarga']?.text = '${hargaVarian.round()}';
        _pecahCtrls['po-$i-unit']?.text =
            isi % 1 == 0 ? '${isi.toInt()}' : '$isi';
        _satuanBaseline['po-$i-satuanHarga'] = hargaVarian;
        // Harga acuan baris = satuan x/÷ angka (lihat _acuanDariOp).
        _poCtrls['$i-harga']?.text =
            '${_acuanDariOp(hargaVarian, isi, op).round()}';
      } else {
        _poCtrls['$i-harga']?.text = '${hargaVarian.round()}';
      }
      // [Qty] sengaja tidak disentuh. Chain tidak disentuh.
    });
    // FIX (chat ini): commit supaya PoItem (model) ikut berubah, bukan
    // cuma controller. Tanpa ini, _simpanSemuaKeDB (draf PO auto-save)
    // menulis nama/harga LAMA dari PoItem -> hasil swap hilang kalau
    // tutup aplikasi sebelum M+ / = / save. _simpanPO sendiri sudah
    // benar karena membaca _poCtrls, tapi draf butuh model yang sinkron.
    // _commitSemuaBarisPO tidak mengutak-atik kotak pecah ([Harga] /
    // [Angka Satuan] tetap harga varian / isi) dan tidak mengubah chain.
    _commitSemuaBarisPO();
  }


  Widget _panelCek() {
    if (_stepCtrls.length != steps.length * 5) _bangunStepCtrls();
    _syncChainCtrls();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text(
        'Centang baris yang sudah dicek. Tap field untuk edit lewat keyboard bawah.',
        style: TextStyle(fontSize: 11, color: Colors.grey),
      ),
      const SizedBox(height: 6),
      if (steps.isEmpty)
        const Center(child: Text('Belum ada step. Pencet = dulu.')),
      if (steps.isNotEmpty)
        Expanded(
          child: ListView.builder(
            itemCount: steps.length,
            itemBuilder: (_, i) {
              final chainI = (steps[i]['chain'] as List?)
                      ?.map((e) => Map<String, dynamic>.from(e as Map))
                      .toList() ??
                  [];
              return _barisItem(
                index: i,
                tag: 'step',
                cNama: _stepCtrls['$i-nama']!,
                cHarga: _stepCtrls['$i-harga']!,
                cSatuan: _stepCtrls['$i-satuan']!,
                cQty: _stepCtrls['$i-qty']!,
                dicek: _stepTerpilih.contains(i),
                onCek: () => setState(() {
                  if (_stepTerpilih.contains(i)) {
                    _stepTerpilih.remove(i);
                  } else {
                    _stepTerpilih.add(i);
                  }
                }),
                onHapus: () => setState(() {
                  steps.removeAt(i);
                  _stepTerpilih.remove(i);
                  _geserStateBarisSetelahHapus('step', i);
                  _bangunStepCtrls();
                }),
                tampilChain: true,
                chain: chainI,
                chainCtrls: List.generate(
                    chainI.length, (j) => _chainCtrls['step-$i-chain-$j']!),
                onChainTambah: () {
                  _commitBarisStep(i);
                  setState(() {
                    (steps[i]['chain'] as List)
                        .add({'ops': 'x', 'angka': 1.0, 'user': true});
                  });
                },
                onChainOps: (j) {
                  setState(() {
                    const opsList = ['x', '÷', '+', '-', 'POT'];
                    final cur =
                        (steps[i]['chain'] as List)[j]['ops']?.toString() ??
                            'x';
                    (steps[i]['chain'] as List)[j]['ops'] =
                        opsList[(opsList.indexOf(cur) + 1) % opsList.length];
                  });
                  _commitBarisStep(i);
                },
                onChainHapus: (j) {
                  _commitBarisStep(i);
                  setState(() {
                    (steps[i]['chain'] as List).removeAt(j);
                    final ch = steps[i]['chain'] as List;
                    for (var k = 0; k < ch.length; k++) {
                      _chainCtrls['step-$i-chain-$k']?.text =
                          '${((ch[k] as Map)['angka'] as num?)?.toDouble() ?? 0}';
                    }
                    final keysToDrop = _chainCtrls.keys
                        .where((key) =>
                            key.startsWith('step-$i-chain-') &&
                            (int.tryParse(key.split('-').last) ?? -1) >=
                                ch.length)
                        .toList();
                    for (final kd in keysToDrop) {
                      _chainCtrls.remove(kd)?.dispose();
                    }
                  });
                },
                onMPlus: () => _logKePO(i),
              );
            },
          ),
        ),
    ]);
  }

  List<Map<String, dynamic>> _entriVarianLS(Map<String, dynamic> b) {
    final hasil = <Map<String, dynamic>>[];
    final namaVarian = '${b['varian'] ?? ''}'
        .split(',')
        .map((x) => x.trim())
        .where((x) => x.isNotEmpty)
        .toList();
    String labelDari(Map m) {
      final sb = '${m['satuanBaru'] ?? ''}';
      final st = '${m['satuan'] ?? ''}';
      return sb.trim().isNotEmpty ? sb : st;
    }

    final perVarian = (b['satuanPerVarian'] as List?) ?? [];
    if (perVarian.isNotEmpty) {
      for (var gi = 0; gi < perVarian.length; gi++) {
        final grup = (perVarian[gi] as List?) ?? [];
        final nama = gi < namaVarian.length ? namaVarian[gi] : '';
        final hargaListB = (b['hargaList'] as List?) ?? [];
        final hargaVarianGi = gi < hargaListB.length
            ? (double.tryParse('${hargaListB[gi]}') ?? 0)
            : (gi == 0 ? (double.tryParse('${b['harga1'] ?? ''}') ?? 0) : 0.0);
        var pertama = true;
        for (final x in grup) {
          final m = Map<String, dynamic>.from(x as Map);
          final label = labelDari(m);
          if (label.trim().isEmpty) continue;
          hasil.add({
            'varian': ((m['varian'] as String?)?.trim().isNotEmpty == true
                ? m['varian'].toString()
                : nama),
            'tampilVarian': pertama,
            'satuan': label,
            'nominal': double.tryParse('${m['nominal'] ?? ''}') ?? 0.0,
            'op': m['op']?.toString() ?? 'x',
            'isi': double.tryParse('${m['isi'] ?? ''}') ?? 0.0,
            'hargaVarian': hargaVarianGi,
          });
          pertama = false;
        }
      }
    }
    if (hasil.isEmpty) {
      var pertama = true;
      for (final x in (b['satuanList'] as List?) ?? []) {
        final m = Map<String, dynamic>.from(x as Map);
        final label = labelDari(m);
        if (label.trim().isEmpty) continue;
        hasil.add({
          'varian': ((m['varian'] as String?)?.trim().isNotEmpty == true
              ? m['varian'].toString()
              : (namaVarian.isNotEmpty ? namaVarian.first : '')),
          'tampilVarian': pertama,
          'satuan': label,
          'nominal': double.tryParse('${m['nominal'] ?? ''}') ?? 0.0,
          'op': m['op']?.toString() ?? 'x',
          'isi': double.tryParse('${m['isi'] ?? ''}') ?? 0.0,
          'hargaVarian': double.tryParse('${b['harga1'] ?? ''}') ?? 0.0,
        });
        pertama = false;
      }
    }
    return hasil;
  }

  Map<String, dynamic> _barisDasarLS(Map<String, dynamic> b) {
    final perVarian = (b['satuanPerVarian'] as List?) ?? [];
    Map<String, dynamic>? row;
    if (perVarian.isNotEmpty) {
      final grup = (perVarian[0] as List?) ?? [];
      for (final x in grup) {
        final m = Map<String, dynamic>.from(x as Map);
        if (m['dasar'] == true) {
          row = m;
          break;
        }
      }
      row ??=
          grup.isNotEmpty ? Map<String, dynamic>.from(grup.first as Map) : null;
    }
    row ??= ((b['satuanList'] as List?) ?? []).isNotEmpty
        ? Map<String, dynamic>.from(((b['satuanList'] as List).first as Map))
        : null;
    final hargaVarian = double.tryParse('${b['harga1'] ?? ''}') ?? 0.0;
    if (row == null) {
      return {'op': 'x', 'isi': 0.0, 'hargaVarian': hargaVarian};
    }
    return {
      'op': row['op']?.toString() ?? 'x',
      'isi': double.tryParse('${row['isi'] ?? ''}') ?? 0.0,
      'hargaVarian': hargaVarian,
    };
  }

  Widget _panelLS() {
    final q = queryLS.toLowerCase();
    final filtered = daftarBarang.where((b) {
      if (q.isEmpty) return true;
      return b['nama'].toString().toLowerCase().contains(q) ||
          b['kode'].toString().toLowerCase().contains(q) ||
          b['kategori'].toString().toLowerCase().contains(q);
    }).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: TextField(
            controller: _lsCariC,
            readOnly: true,
            showCursor: true,
            onTap: () => _aktifkanField(_lsCariC, 1),
            decoration: dec('Cari kode / nama / kategori...'),
            onChanged: (v) => setState(() => queryLS = v),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          height: 36,
          width: 36,
          child: GestureDetector(
            // LS KILAT: tap + = form Tambah Barang seperti semula,
            // tekan lama + = draft kilat @varian/+satuan. Algoritma dan
            // flow simpan kedua jalur sama persis (satu sheet, satu state).
            onLongPress: () => bukaFormTambahBarang(kilat: true),
            child: FilledButton(
            onPressed: bukaFormTambahBarang,
            style: FilledButton.styleFrom(
                padding: EdgeInsets.zero, shape: const CircleBorder()),
            child: const Text('+',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            ),
          ),
        ),
      ]),
      const SizedBox(height: 6),
      if (filtered.isEmpty)
        const Center(child: Text('Belum ada barang. Tap + untuk tambah.')),
      if (filtered.isNotEmpty)
        Expanded(
          child: ListView.builder(
            itemCount: filtered.length,
            itemBuilder: (_, i) {
              final b = filtered[i];
              final idxDaftar =
                  daftarBarang.indexWhere((x) => x['kode'] == b['kode']);
              final aktif =
                  barangDipilih != null && barangDipilih!['kode'] == b['kode'];
              final entriVarian = _entriVarianLS(b);
              final dasarLS = _barisDasarLS(b);
              final kodeB = b['kode'].toString();
              final expanded = _lsExpand.contains(kodeB);
              return Container(
                margin: const EdgeInsets.only(bottom: 4),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: aktif ? Colors.green.shade100 : Colors.green.shade50,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      onTap: () {
                        final h1 = double.tryParse(b['harga1']
                                .toString()
                                .replaceAll(RegExp(r'[^0-9.]'), '')) ??
                            0;
                        setState(() {
                          // Varian dasar (grup pertama) untuk format NamaBarang=>varian.
                          final varianDasar = entriVarian.isNotEmpty
                              ? '${entriVarian.first['varian'] ?? ''}'.trim()
                              : '';
                          barangDipilih = {
                            'kode': b['kode'].toString(),
                            'nama': b['nama'].toString(),
                            'kategori': b['kategori'].toString(),
                            'harga1': b['harga1'].toString(),
                            'satuan': (b['satuan'] ?? '').toString(),
                            'varian': varianDasar,
                            'opPecah': dasarLS['op']?.toString() ?? 'x',
                            'isiSatuan': '${dasarLS['isi']}',
                            'hargaVarian': '${dasarLS['hargaVarian']}',
                          };
                          _hargaAcuanVarian = h1 > 0 ? h1 : null;
                          _hargaLayarDiubah = false;
                          _qtyMPlus = null;
                          adaQtyHitung = false;
                          // Layar atas: NamaBarang=>varian-satuan, tanpa kata "Saran".
                          ekspresi = varianDasar.isEmpty
                              ? "${b['nama']}"
                              : "${b['nama']}=>$varianDasar-${b['satuan']}";
                          layar = _groupBacktick(h1.toStringAsFixed(0));
                          entryBaru = true;
                          _resetKeyboard();
                        });
                      },
                      child: Row(children: [
                        CircleAvatar(
                          radius: 14,
                          child: Text(
                            b['nama'].toString().isEmpty
                                ? '?'
                                : b['nama'].toString()[0].toLowerCase(),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text.rich(
                            TextSpan(children: [
                              TextSpan(
                                text: '${b['nama']}',
                                style: const TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.bold),
                              ),
                              TextSpan(
                                text: '  •  ${b['kategori']}',
                                style: const TextStyle(
                                    fontSize: 11, color: Colors.grey),
                              ),
                            ]),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          icon: Icon(
                            expanded
                                ? Icons.close_fullscreen
                                : Icons.open_in_full,
                            size: 18,
                            color: Colors.teal,
                          ),
                          tooltip:
                              expanded ? 'Ciutkan' : 'Maximize - lihat varian',
                          padding: EdgeInsets.zero,
                          constraints:
                              const BoxConstraints(minWidth: 28, minHeight: 28),
                          onPressed: () => setState(() {
                            if (expanded) {
                              _lsExpand.remove(kodeB);
                            } else {
                              _lsExpand.add(kodeB);
                            }
                          }),
                        ),
                        IconButton(
                          icon: const Icon(Icons.edit,
                              size: 18, color: Colors.teal),
                          tooltip: 'Edit barang',
                          padding: EdgeInsets.zero,
                          constraints:
                              const BoxConstraints(minWidth: 28, minHeight: 28),
                          onPressed: () => bukaFormTambahBarang(barangEdit: b),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete,
                              size: 18, color: Colors.red),
                          tooltip: 'Hapus barang',
                          padding: EdgeInsets.zero,
                          constraints:
                              const BoxConstraints(minWidth: 28, minHeight: 28),
                          onPressed: () {
                            if (idxDaftar >= 0) {
                              setState(() {
                                daftarBarang.removeAt(idxDaftar);
                                if (barangDipilih != null &&
                                    barangDipilih!['kode'] == b['kode']) {
                                  barangDipilih = null;
                                  _hargaAcuanVarian = null;
                                  _hargaLayarDiubah = false;
                                }
                              });
                            }
                          },
                        ),
                      ]),
                    ),
                    if (expanded) ...[
                      const SizedBox(height: 4),
                      Container(
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey.shade300),
                          borderRadius: BorderRadius.circular(8),
                          color: Colors.white,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (entriVarian.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 6),
                                child: Text(
                                  'Belum ada varian',
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: Colors.grey.shade600),
                                ),
                              ),
                            for (var ei = 0; ei < entriVarian.length; ei++) ...[
                              if (ei > 0)
                                Container(
                                    height: 1, color: Colors.grey.shade200),
                              InkWell(
                                onTap: () {
                                  final nomDouble =
                                      (entriVarian[ei]['nominal'] as double);
                                  final nomInt = nomDouble.round();
                                  final namaVarianTap =
                                      '${entriVarian[ei]['varian'] ?? ''}'
                                          .trim();
                                  final satVar =
                                      '${entriVarian[ei]['satuan'] ?? ''}'
                                          .trim();
                                  final opVar =
                                      entriVarian[ei]['op']?.toString() ?? 'x';
                                  final isiVar =
                                      (entriVarian[ei]['isi'] as num?)
                                              ?.toDouble() ??
                                          1;
                                  final hargaVarAcuan =
                                      (entriVarian[ei]['hargaVarian'] as num?)
                                              ?.toDouble() ??
                                          nomDouble;
                                  setState(() {
                                    barangDipilih = {
                                      'kode': b['kode'].toString(),
                                      'nama': b['nama'].toString(),
                                      'kategori': b['kategori'].toString(),
                                      'harga1': nomInt.toString(),
                                      'satuan': satVar,
                                      'varian': namaVarianTap,
                                      'opPecah': opVar,
                                      'isiSatuan':
                                          '${isiVar > 0 ? isiVar : 1.0}',
                                      'hargaVarian':
                                          '${hargaVarAcuan > 0 ? hargaVarAcuan : nomDouble}',
                                    };
                                    _hargaAcuanVarian = nomDouble > 0
                                        ? nomDouble
                                        : hargaVarAcuan;
                                    _hargaLayarDiubah = false;
                                    _qtyMPlus = null;
                                    adaQtyHitung = false;
                                    opPending = '';
                                    op = '';
                                    // Layar atas: NamaBarang=>varian-satuan, tanpa kata "Saran".
                                    ekspresi = namaVarianTap.isEmpty
                                        ? "${b['nama']}"
                                        : "${b['nama']}=>$namaVarianTap-$satVar";
                                    layar = _groupBacktick(
                                        (nomDouble > 0
                                                ? nomInt
                                                : hargaVarAcuan.round())
                                            .toString());
                                    entryBaru = true;
                                    _resetKeyboard();
                                  });
                                },
                                child: Container(
                                  color: (barangDipilih != null &&
                                          barangDipilih!['kode'] ==
                                              b['kode'].toString() &&
                                          barangDipilih!['satuan'] ==
                                              '${entriVarian[ei]['satuan']}' &&
                                          barangDipilih!['harga1'] ==
                                              (entriVarian[ei]['nominal']
                                                      as double)
                                                  .round()
                                                  .toString())
                                      ? Colors.green.shade100
                                      : Colors.transparent,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 6),
                                  child: Text(
                                    '${entriVarian[ei]['varian'] ?? ''}'.trim().isNotEmpty
                                        ? '${entriVarian[ei]['varian']} => ${entriVarian[ei]['satuan']} ✓ ${formatRupiah((entriVarian[ei]['nominal'] as double).round())}'
                                        : '${entriVarian[ei]['satuan']} ✓ ${formatRupiah((entriVarian[ei]['nominal'] as double).round())}',
                                    style: const TextStyle(fontSize: 12),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ],
                            if (entriVarian.isNotEmpty)
                              Container(
                                  height: 1, color: Colors.grey.shade200),
                            InkWell(
                              onTap: () => bukaFormTambahBarang(barangEdit: b),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 6),
                                child: Text(
                                  '+ Tambah varian',
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.teal.shade700,
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
    ]);
  }

  Widget _panelRiw() {
    if (_stepCtrls.length != steps.length * 5) _bangunStepCtrls();
    _syncChainCtrls();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Expanded(
          child: Text(
            'Log hitung. Tap → PO untuk pakai lagi baris ini ke PO.',
            style: TextStyle(fontSize: 11, color: Colors.grey),
          ),
        ),
        TextButton.icon(
          icon: const Icon(Icons.delete_sweep, size: 18),
          label: const Text('Hapus Semua'),
          onPressed: () => setState(() {
            steps.clear();
            _stepTerpilih.clear();
            _bersihkanSemuaStatePecah('step');
            _disposeMapCtrls(_stepCtrls);
          }),
        ),
      ]),
      const SizedBox(height: 6),
      if (steps.isEmpty)
        const Center(
          child: Text(
            'Belum ada log step. Hitung / pencet = / M+ dulu.',
            textAlign: TextAlign.center,
          ),
        ),
      if (steps.isNotEmpty)
        Expanded(
          child: ListView.builder(
            itemCount: steps.length,
            itemBuilder: (_, i) {
              final chainI = (steps[i]['chain'] as List?)
                      ?.map((e) => Map<String, dynamic>.from(e as Map))
                      .toList() ??
                  [];
              return _barisItem(
                index: i,
                tag: 'step',
                cNama: _stepCtrls['$i-nama']!,
                cHarga: _stepCtrls['$i-harga']!,
                cSatuan: _stepCtrls['$i-satuan']!,
                cQty: _stepCtrls['$i-qty']!,
                onTapNama: () => _pilihVarianUntukStep(i),
                dicek: _stepTerpilih.contains(i),
                onCek: () => setState(() {
                  if (_stepTerpilih.contains(i)) {
                    _stepTerpilih.remove(i);
                  } else {
                    _stepTerpilih.add(i);
                  }
                }),
                onHapus: () => setState(() {
                  steps.removeAt(i);
                  _stepTerpilih.remove(i);
                  _geserStateBarisSetelahHapus('step', i);
                  _bangunStepCtrls();
                }),
                // FIX CPS (chat ini, lingkaran hitam): tap ->PO muncul
                // dropdown 2 opsi: Buat PO (PO baru) / Edit PO (pilih
                // nomor PO, baris ini ditambahkan ke PO itu).
                tombolExtra: Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: PopupMenuButton<String>(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.teal.shade50,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.teal.shade200),
                      ),
                      child: const Text('→ PO',
                          style: TextStyle(color: Colors.teal)),
                    ),
                    onSelected: (v) {
                      if (v == 'buat') {
                        _riwBuatPoBaru(i);
                      } else {
                        _riwEditPo(i);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'buat', child: Text('Buat PO')),
                      PopupMenuItem(value: 'edit', child: Text('Edit PO')),
                    ],
                  ),
                ),
                tampilChain: true,
                chain: chainI,
                chainCtrls: List.generate(
                    chainI.length, (j) => _chainCtrls['step-$i-chain-$j']!),
                onChainTambah: () {
                  _commitBarisStep(i);
                  setState(() {
                    (steps[i]['chain'] as List)
                        .add({'ops': 'x', 'angka': 1.0, 'user': true});
                  });
                },
                onChainOps: (j) {
                  setState(() {
                    const opsList = ['x', '÷', '+', '-', 'POT'];
                    final cur =
                        (steps[i]['chain'] as List)[j]['ops']?.toString() ??
                            'x';
                    (steps[i]['chain'] as List)[j]['ops'] =
                        opsList[(opsList.indexOf(cur) + 1) % opsList.length];
                  });
                  _commitBarisStep(i);
                },
                onChainHapus: (j) {
                  _commitBarisStep(i);
                  setState(() {
                    (steps[i]['chain'] as List).removeAt(j);
                    final ch = steps[i]['chain'] as List;
                    for (var k = 0; k < ch.length; k++) {
                      _chainCtrls['step-$i-chain-$k']?.text =
                          '${((ch[k] as Map)['angka'] as num?)?.toDouble() ?? 0}';
                    }
                    final keysToDrop = _chainCtrls.keys
                        .where((key) =>
                            key.startsWith('step-$i-chain-') &&
                            (int.tryParse(key.split('-').last) ?? -1) >=
                                ch.length)
                        .toList();
                    for (final kd in keysToDrop) {
                      _chainCtrls.remove(kd)?.dispose();
                    }
                  });
                },
              );
            },
          ),
        ),
    ]);
  }

  Widget _panelCps() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      // CPS LAMBANG: panduan hanya chip simbol ini, tanpa keterangan lain.
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final chip in const [
            ('#', 'nama'),
            ('@', 'varian'),
            ('/', 'satuan'),
            ('=', 'harga'),
            ('" / x', 'qty'),
            ('!', 'kode'),
            ('~', 'kategori'),
            ('%', 'POT'),
          ])
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFFE8EEF7),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: const Color(0xFFD3DEEE)),
              ),
              child: RichText(
                text: TextSpan(
                  style: const TextStyle(fontSize: 12, color: Colors.black87),
                  children: [
                    TextSpan(
                      text: '${chip.$1} ',
                      style: const TextStyle(
                        color: Color(0xFF2D7DFF),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    TextSpan(text: chip.$2),
                  ],
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 6),
      TextField(
        controller: _cpsTempelC,
        maxLines: 3,
        readOnly: true,
        showCursor: true,
        onTap: () => _aktifkanField(_cpsTempelC, 1),
        decoration: dec('Tempel di sini...'),
      ),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            icon: const Icon(Icons.paste, size: 18),
            label: const Text('Tempel Clipboard'),
            onPressed: () async {
              final d = await Clipboard.getData(Clipboard.kTextPlain);
              final t = d?.text ?? '';
              if (t.isNotEmpty && mounted) setState(() => _cpsTempelC.text = t);
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: ElevatedButton.icon(
            icon: const Icon(Icons.auto_fix_high, size: 18),
            label: const Text('Urai jadi Baris'),
            onPressed: () {
              // FIX CPS (chat ini, point 6): Urai langsung auto-masuk RIW
              // sebagai draf (steps). _cpsBaris TETAP disimpan untuk
              // tombol Edit PO / Buat PO di bawah — tidak dibersihkan.
              // Urai 2x dengan teks sama tidak ganda: dicek dulu.
              final baru = _cpsTempelC.text
                  .split('\n')
                  .where((l) => l.trim().isNotEmpty)
                  .map(_parseSatuCPS)
                  .toList();
              final sama = baru.length == _cpsBaris.length &&
                  baru.asMap().entries.every((e) =>
                      '${e.value['nama']}' == '${_cpsBaris[e.key]['nama']}' &&
                      e.value['qty'] == _cpsBaris[e.key]['qty'] &&
                      e.value['harga'] == _cpsBaris[e.key]['harga']);
              setState(() {
                _cpsBaris = baru;
              });
              // FIX CPS V2: tetap di panel CPS, tidak buka CEK / RIW.
              if (!sama && baru.isNotEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text('${baru.length} baris siap. Pencet Buat PO '
                        'atau Edit PO untuk memasukkan SEMUA baris.')));
              }
            },
          ),
        ),
      ]),
      const SizedBox(height: 6),
      if (_cpsBaris.isEmpty)
        const Text(
          'Belum ada baris. Tempel teks lalu pencet Urai jadi Baris.',
          textAlign: TextAlign.center,
        ),
      // FIX CPS V2: jumlah baris kelihatan, biar jelas semua ikut masuk PO
      // walau daftar di bawah harus di-scroll.
      if (_cpsBaris.isNotEmpty)
        Text('${_cpsBaris.length} baris siap • total '
            '${formatRupiah(_cpsBaris.fold<double>(0, (a, r) => a + ((r['qty'] as num?)?.toDouble() ?? 0) * ((r['harga'] as num?)?.toDouble() ?? 0) * (1 - (((r['pot'] as num?)?.toDouble() ?? 0).clamp(0, 100) / 100))).round())}',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
      if (_cpsBaris.isNotEmpty)
        Expanded(
          child: ListView.builder(
            itemCount: _cpsBaris.length,
            itemBuilder: (_, i) {
              final r = _cpsBaris[i];
              final potCps = (r['pot'] as num?)?.toDouble() ?? 0;
              final jumlah = ((r['qty'] as num?)?.toDouble() ?? 0) *
                  ((r['harga'] as num?)?.toDouble() ?? 0) *
                  (1 - (potCps.clamp(0, 100) / 100));
              final namaCps = '${r['nama']}';
              final varianCps = '${r['varian'] ?? ''}'.trim();
              final namaTampilCps =
                  varianCps.isEmpty ? namaCps : '$namaCps=>$varianCps';
              final infoCps = [
                if ('${r['kode'] ?? ''}'.trim().isNotEmpty)
                  '${r['kode']}',
                if ('${r['kategori'] ?? ''}'.trim().isNotEmpty)
                  '${r['kategori']}',
                if (potCps != 0) 'POT ${formatHasil(potCps)}%',
              ].join(' • ');
              final saranCps = _barangDariNama(namaCps) == null
                  ? _saranNamaBarang(namaCps)
                  : <Map<String, dynamic>>[];
              return Container(
                // FIX CPS V2: baris lebih ringkas supaya 2-3 barang kelihatan.
                margin: const EdgeInsets.only(bottom: 4),
                padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(namaTampilCps,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                            Text(
                              'Qty ${r['qty']} x ${formatRupiah(((r['harga'] as num?)?.toDouble() ?? 0).round())} ${r['satuan'] ?? ''} = ${formatRupiah(jumlah.round())}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            if (infoCps.isNotEmpty)
                              Text(
                                infoCps,
                                style: const TextStyle(
                                    fontSize: 11, color: Colors.grey),
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.delete,
                            size: 18, color: Colors.red),
                        onPressed: () => setState(() => _cpsBaris.removeAt(i)),
                      ),
                    ]),
                    if (saranCps.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Text('Maksudnya?',
                                style: TextStyle(
                                    fontSize: 11, color: Colors.grey)),
                            for (final b in saranCps)
                              ActionChip(
                                label: Text('${b['nama']}',
                                    style: const TextStyle(fontSize: 11)),
                                onPressed: () => setState(() {
                                  final lama = '${r['nama']}'.toLowerCase();
                                  r['nama'] = '${b['nama']}';
                                  // V17 (CPS): tap saran hanya ganti nama +
                                  // simpan alias. Harga TIDAK diisi dari
                                  // master — baris CPS default tetap 0.
                                  _aliasCopas[lama] = '${b['kode']}';
                                }),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(
          child: ElevatedButton.icon(
            icon: const Icon(Icons.edit, size: 18),
            label: Text(_cpsBaris.isEmpty
                ? 'Edit PO'
                : 'Edit PO (${_cpsBaris.length})'),
            // FIX CPS (chat ini, lingkaran kuning): pilih nomor PO,
            // semua baris CPS ditambahkan ke nomor PO yang di-tap.
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.amber.shade600,
              foregroundColor: Colors.black,
            ),
            onPressed: _cpsBaris.isEmpty ? null : _cpsEditPo,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: ElevatedButton.icon(
            icon: const Icon(Icons.add, size: 18),
            label: Text(_cpsBaris.isEmpty
                ? 'Buat PO'
                : 'Buat PO (${_cpsBaris.length})'),
            // FIX CPS (chat ini, lingkaran hijau): auto jadikan PO baru,
            // sama fungsinya seperti LS, iterasi M+, akhiri dengan =.
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green.shade600,
              foregroundColor: Colors.white,
            ),
            onPressed: _cpsBaris.isEmpty ? null : _cpsBuatPoBaru,
          ),
        ),
      ]),
    ]);
  }

  // Arsip PO model folder: pelanggan (biru) > tanggal (kuning) > PO (hijau).
  // Tap folder yang sudah terbuka = tutup lagi (back), seperti buka folder.
  String? _arsipPelangganBuka;
  String? _arsipTanggalBuka;

  String _tanggalArsip(Map<String, dynamic> pp) {
    final raw = '${pp['tanggal'] ?? ''}';
    final dt = DateTime.tryParse(raw);
    if (dt != null) {
      return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
    }
    if (raw.length >= 10) return raw.substring(0, 10);
    return 'Tanpa Tanggal';
  }

  double _totalArsip(Iterable<Map<String, dynamic>> list) =>
      list.fold<double>(
          0, (a, m) => a + ((m['total'] as num?)?.toDouble() ?? 0));

  // Daftar baris arsip yang tampil: folder yang dibuka ikut menampilkan isinya.
  List<Map<String, dynamic>> _barisArsip() {
    final hasil = <Map<String, dynamic>>[];
    final pelangganUrut = <String>[];
    for (final pp in _poTersimpan) {
      final nm = '${pp['pelanggan'] ?? 'Tanpa Nama'}'.trim();
      if (!pelangganUrut.contains(nm)) pelangganUrut.add(nm);
    }
    for (final nm in pelangganUrut) {
      final poPelanggan = <Map<String, dynamic>>[];
      for (var i = 0; i < _poTersimpan.length; i++) {
        if ('${_poTersimpan[i]['pelanggan'] ?? 'Tanpa Nama'}'.trim() == nm) {
          poPelanggan.add(_poTersimpan[i]);
        }
      }
      hasil.add({
        'jenis': 'pelanggan',
        'nama': nm,
        'total': _totalArsip(poPelanggan),
        'jumlahPo': poPelanggan.length,
      });
      if (_arsipPelangganBuka != nm) continue;
      final tanggalUrut = <String>[];
      for (final pp in poPelanggan) {
        final t = _tanggalArsip(pp);
        if (!tanggalUrut.contains(t)) tanggalUrut.add(t);
      }
      for (final t in tanggalUrut) {
        final poTanggal =
            poPelanggan.where((pp) => _tanggalArsip(pp) == t).toList();
        hasil.add({
          'jenis': 'tanggal',
          'tanggal': t,
          'total': _totalArsip(poTanggal),
          'jumlahPo': poTanggal.length,
        });
        if (_arsipTanggalBuka != t) continue;
        for (var i = 0; i < _poTersimpan.length; i++) {
          final pp = _poTersimpan[i];
          if ('${pp['pelanggan'] ?? 'Tanpa Nama'}'.trim() == nm &&
              _tanggalArsip(pp) == t) {
            hasil.add({'jenis': 'po', 'idx': i});
          }
        }
      }
    }
    return hasil;
  }

  Widget _folderPelangganArsip(String nama, double total, int jumlahPo) {
    final buka = _arsipPelangganBuka == nama;
    return InkWell(
      onTap: () => setState(() {
        if (buka) {
          _arsipPelangganBuka = null;
          _arsipTanggalBuka = null;
        } else {
          _arsipPelangganBuka = nama;
          _arsipTanggalBuka = null;
        }
      }),
      // Baris kastamer arsip in-app: BUKAN folder. Tampilan folder hanya
      // untuk widget homescreen. Di sini baris datar biasa, tap buka/tutup.
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        margin: const EdgeInsets.only(bottom: 4),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Colors.black12)),
        ),
        child: Row(children: [
          Expanded(
            child: Text(nama,
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
          Text('$jumlahPo PO • ${formatRupiah(total.round())}',
              style: const TextStyle(fontSize: 12, color: Colors.black54)),
        ]),
      ),
    );
  }

  Widget _folderTanggalArsip(String tanggal, double total, int jumlahPo) {
    final buka = _arsipTanggalBuka == tanggal;
    return InkWell(
      onTap: () => setState(() {
        if (buka) {
          _arsipTanggalBuka = null;
        } else {
          _arsipTanggalBuka = tanggal;
        }
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        margin: const EdgeInsets.only(left: 16, bottom: 4),
        decoration: BoxDecoration(
          color: Colors.amber.shade50,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.amber.shade300),
        ),
        child: Row(children: [
          Icon(buka ? Icons.folder_open : Icons.folder,
              color: Colors.amber.shade800),
          const SizedBox(width: 8),
          Expanded(
            child: Text(tanggal,
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
          Text('$jumlahPo PO • ${formatRupiah(total.round())}',
              style: const TextStyle(fontSize: 12, color: Colors.black54)),
          Icon(buka ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_right,
              color: Colors.amber.shade800),
        ]),
      ),
    );
  }

  Widget _barisPoArsip(Map<String, dynamic> pp, int idx) {
    final orderKartu = _bangunOrderKartu(pp);
    final total = (pp['total'] as num?)?.toDouble() ?? 0;
    return InkWell(
      onTap: () => _muatPO(pp),
      child: Container(
        margin: const EdgeInsets.only(left: 32, bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.green.shade50,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.green.shade200),
        ),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${pp['nomor'] ?? ''}',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 13)),
                Text(
                    '${orderKartu.items.length} item • ${formatRupiah(total.round())}',
                    style:
                        const TextStyle(fontSize: 12, color: Colors.black54)),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.edit, size: 20, color: Colors.teal),
            tooltip: 'Edit PO',
            onPressed: () => _aksiPo(idx, 'edit'),
          ),
          IconButton(
            icon: const Icon(Icons.visibility, size: 20, color: Colors.indigo),
            tooltip: 'Preview Nota',
            onPressed: () => _aksiPo(idx, 'preview'),
          ),
          IconButton(
            icon: const Icon(Icons.picture_as_pdf, size: 20, color: Colors.red),
            tooltip: 'Share PDF ke WA',
            onPressed: () => _aksiPo(idx, 'pdf'),
          ),
          IconButton(
            icon: const Icon(Icons.delete, size: 20, color: Colors.red),
            tooltip: 'Hapus PO tersimpan',
            onPressed: () => _aksiPo(idx, 'hapus'),
          ),
        ]),
      ),
    );
  }

  // Aksi baris PO arsip: edit / preview / pdf — ketiganya memuat PO dulu,
  // sama seperti tap kartu PO lama, lalu jalankan aksi yang diminta.
  // SATU-SATUNYA tempat aksi PO diputuskan. Ikon biru di dalam aplikasi
  // dan ikon hitam di widget WAJIB memanggil fungsi ini — jangan ada
  // switch aksi kedua di tempat lain, supaya keduanya tidak bisa beda.
  // Tanda tangan mengikuti file ini: idx (bukan Map po, bukan pos widget),
  // karena _bukaArsipPo / _hapusArsipPo / _poKeIndex di file ini pakai idx.
  Future<void> _aksiPo(int idx, String aksi) async {
    switch (aksi) {
      case 'edit':
      case 'preview':
      case 'pdf':
      case 'buka':
        _bukaArsipPo(idx, aksi);
        break;
      case 'cek':
        // V15: ikon lingkaran widget -> balik status dicek PO ini.
        // Sebelumnya 'cek' jatuh ke default (_poKeIndex) jadi cuma
        // membuka PO, centangnya tidak berubah.
        await _toggleCekArsipPo(idx);
        break;
      case 'hapus':
        await _hapusArsipPo(idx);
        break;
      default:
        _poKeIndex(idx);
        break;
    }
  }

  void _bukaArsipPo(int idx, String aksi) {
    if (idx < 0 || idx >= _poTersimpan.length) return;
    _poKeIndex(idx);
    setState(() {
      poTerbuka = true;
      _tombolKuningAktif = '';
      _resetKeyboard();
    });
    if (aksi == 'preview') {
      _tampilNota();
    } else if (aksi == 'pdf') {
      _kirimWA();
    }
  }

  Future<void> _hapusArsipPo(int idx) async {
    if (idx < 0 || idx >= _poTersimpan.length) return;
    final dbId = _poTersimpan[idx]['dbId'] as int?;
    if (dbId != null) {
      try {
        await _db.hapusPo(dbId);
      } catch (_) {}
    }
    if (!mounted) return;
    // FIX REVIEW V26 (2.7): sesudah hapus, _poTerbukaIndex ikut geser.
    // Dulu chevron / label "PO n/m" menunjuk PO yang salah, dan kalau
    // PO yang terbuka sendiri yang dihapus, state revisinya tertinggal.
    setState(() {
      _poTersimpan.removeAt(idx);
      if (idx < _poTerbukaIndex) {
        _poTerbukaIndex--;
      } else if (idx == _poTerbukaIndex) {
        _poTerbukaIndex = -1;
        _poRevisi = false;
        _tambahKePoRevisi = false;
        _tambahKePoIndex = -1;
        _tulisUlangPO([]);
        // SEGEL: PO-nya sudah tidak ada, garamnya jangan bocor ke PO berikut.
        _garamAktif = '';
        _tanggalAktif = null;
      }
    });
    await PoHomescreenSync.simpan(_poTersimpan);
  }

  // FIX REVIEW V26 (1.1): konversi baris in-memory -> bentuk DB.
  // Baris in-memory pakai 'nama'/'step'/'chain'. Bentuk DB pakai
  // 'namaBarang'/'rumus'/'chain'. Dulu toggle cek mengirim bentuk
  // in-memory ke updatePo -> nama & step hilang saat load berikutnya.
  List<Map<String, dynamic>> _itemsKeBentukDB(List<dynamic> items) {
    return items.map((e) {
      final m = Map<String, dynamic>.from(e as Map);
      return <String, dynamic>{
        'item':
            "${m['nama'] ?? ''} : ${formatHasil(((m['qty'] as num?)?.toDouble() ?? 0))} x ${formatRupiah(((m['harga'] as num?)?.toDouble() ?? 0).round())} = ${formatRupiah(((m['jumlah'] as num?)?.toDouble() ?? 0).round())}",
        'rumus': '${m['step'] ?? ''}',
        'namaBarang': '${m['nama'] ?? ''}',
        'hargaAcuan': (m['harga'] as num?)?.toDouble() ?? 0,
        'satuanAngka': 1,
        'opSatuan': 'x',
        'harga': (m['harga'] as num?)?.toDouble() ?? 0,
        'qty': (m['qty'] as num?)?.toDouble() ?? 0,
        'jumlah': (m['jumlah'] as num?)?.toDouble() ?? 0,
        'satuan': '${m['satuan'] ?? ''}',
        'chain': (m['chain'] as List?) ?? [],
      };
    }).toList();
  }

  // V15: toggle dicek 1 PO dari ikon lingkaran homescreen widget.
  // Pakai PoDatabase.updatePo yang sudah ada (tanda tangan sama dengan
  // yang dipakai tempat lain), lalu sync ulang supaya widget langsung
  // menampilkan centang baru.
  // FIX REVIEW V26 (1.1 + 1.5): toggle cek dulu kirim bentuk in-memory
  // ke updatePo (nama/step hilang) dan menyimpan dicek sebagai int
  // 1/0 padahal panel membaca `po['dicek'] as bool?` -> TypeError.
  // Sekarang: kirim bentuk DB, simpan dicek sebagai bool, dan kalau
  // tulis DB gagal -> pulang tanpa mengubah apa-apa (tidak ada lagi
  // centang palsu yang hilang sesudah restart).
  Future<void> _toggleCekArsipPo(int idx) async {
    if (idx < 0 || idx >= _poTersimpan.length) return;
    final po = _poTersimpan[idx];
    final dbId = po['dbId'] as int?;
    if (dbId == null) return;
    final dicekSekarang = po['dicek'] == true || po['dicek'] == 1;
    final baru = !dicekSekarang;
    try {
      await _db.updatePo(
        id: dbId,
        tanggal: '${po['tanggal'] ?? ''}',
        pelanggan: '${po['pelanggan'] ?? ''}',
        total: ((po['total'] as num?)?.toDouble() ?? 0),
        items: _itemsKeBentukDB((po['items'] as List?) ?? []),
        nomorWA: '${po['nomorWA'] ?? ''}',
        dicek: baru,
        // SEGEL: dicek TIDAK masuk hitungan segel, tapi kolomnya tetap
        // harus dibawa — kalau tidak, segel lama tertimpa '' di DB.
        kodeAcak: '${po['kodeAcak'] ?? ''}',
        segel: '${po['segel'] ?? ''}',
      );
    } catch (_) {
      return; // Tulis gagal -> jangan tampilkan centang palsu.
    }
    if (!mounted) return;
    setState(() => _poTersimpan[idx]['dicek'] = baru);
    await PoHomescreenSync.simpan(_poTersimpan);
  }

  Widget _panelPO() {
    final barisArsip = _barisArsip();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text(
        'Tap folder pelanggan lalu folder tanggal untuk buka arsip PO. Tap folder lagi untuk tutup. Baris PO: tap untuk muat, edit | preview nota | PDF ke WA | hapus.',
        style: TextStyle(fontSize: 11, color: Colors.grey),
      ),
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          icon: const Icon(Icons.list_alt, size: 18),
          label: const Text('PO Recent (Daftar Item)'),
          onPressed: () => setState(() {
            poTerbuka = true;
            _tombolKuningAktif = '';
            _resetKeyboard();
          }),
        ),
      ),
      const SizedBox(height: 8),
      if (_poTersimpan.isEmpty)
        const Center(
          child: Text(
            'Belum ada PO tersimpan.\nPO aktif tersimpan otomatis sebagai draf.',
            textAlign: TextAlign.center,
          ),
        ),
      if (_poTersimpan.isNotEmpty)
        Expanded(
          child: ListView.builder(
            itemCount: barisArsip.length,
            itemBuilder: (_, k) {
              final baris = barisArsip[k];
              if (baris['jenis'] == 'pelanggan') {
                return _folderPelangganArsip(
                  baris['nama'] as String,
                  (baris['total'] as num).toDouble(),
                  baris['jumlahPo'] as int,
                );
              }
              if (baris['jenis'] == 'tanggal') {
                return _folderTanggalArsip(
                  baris['tanggal'] as String,
                  (baris['total'] as num).toDouble(),
                  baris['jumlahPo'] as int,
                );
              }
              final idx = baris['idx'] as int;
              final pp = _poTersimpan[idx];
              return _barisPoArsip(pp, idx);
            },
          ),
        ),
    ]);
  }

  Widget _panelDaftarItemPO() {
    ref.watch(customerProvider);
    final po = ref.watch(poProvider);
    final n = po.items.length;
    if (_poCtrls.length != n * 5) {
      // FIX REVIEW V26 (2.6): dulu menambah 1 baris lewat M+ memicu
      // rebuild SEMUA controller PO -> edit yang belum di-commit di
      // baris lain tertimpa teks generik. Sekarang: controller yang
      // sudah ada DIPERTAHANKAN, hanya baris baru yang dibuat, dan
      // controller baris yang sudah hilang yang dibuang.
      for (var i = 0; i < n; i++) {
        final it = po.items[i];
        _poCtrls.putIfAbsent(
            '$i-nama', () => TextEditingController(text: it.namaBarang));
        _poCtrls.putIfAbsent(
            '$i-harga',
            () => TextEditingController(
                text: '${(it.hargaSatuan as num).round()}'));
        _poCtrls.putIfAbsent(
            '$i-satuan', () => TextEditingController(text: it.satuan));
        _poCtrls.putIfAbsent(
            '$i-qty',
            () => TextEditingController(
                text: formatHasil((it.qty as num).toDouble())));
        _poCtrls.putIfAbsent(
            '$i-step',
            () => TextEditingController(
                text:
                    '${it.namaBarang} : ${it.qty} x ${formatRupiah(it.hargaSatuan)} = ${formatRupiah(it.qty * it.hargaSatuan)}'));
      }
      final kunciHidup = <String>{};
      for (var i = 0; i < n; i++) {
        kunciHidup.addAll(
            ['$i-nama', '$i-harga', '$i-satuan', '$i-qty', '$i-step']);
      }
      for (final k in _poCtrls.keys.toList()) {
        if (!kunciHidup.contains(k)) _poCtrls.remove(k)?.dispose();
      }
    }
    // FIX 772JT: total tampil = total simpan, SATU sumber: _bacaBarisPO().
    // Dulu panel hitung sendiri pakai _poCtrls harga + chain mentah,
    // jadi tampil 772.000.000 padahal yang tersimpan 10.000.000.
    // Sekarang panel cuma menjumlah 'jumlah' dari _bacaBarisPO()
    // (sudah lewat dedup chain duplikat di atas), persis seperti _simpanPO().
    double total = 0;
    for (final m in _bacaBarisPO()) {
      total += (m['jumlah'] as num?)?.toDouble() ?? 0;
    }
    final saran = _saranPelanggan();
    final tampilSaran =
        (_ctrlKeyboard == _pelangganC || _ctrlKeyboard == _nomorWAC) &&
            !_sembunyiSaranPelanggan &&
            saran.isNotEmpty;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      decoration: const BoxDecoration(
        color: Color(0xFFE0F7E9),
        border: Border(top: BorderSide(color: Color(0xFF2EBD5A), width: 3)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Text(
            'PO - Daftar Item',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0F5132)),
          ),
          const Spacer(),
          TextButton.icon(
            icon: const Icon(Icons.people_alt, size: 16),
            label: const Text('Orang', style: TextStyle(fontSize: 11)),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              minimumSize: const Size(0, 28),
            ),
            onPressed: _bukaHalamanDaftarOrang,
          ),
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Tutup PO, balik ke keypad',
            onPressed: () => setState(() {
              _commitSemuaBarisPO();
              poTerbuka = false;
              _resetKeyboard();
            }),
          ),
        ]),
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
                color: Colors.amber.shade200,
                borderRadius: BorderRadius.circular(16)),
            child: Text(
              'No. PO: ${_nomorPO()}${_poRevisi ? ' (revisi)' : ''}',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 4),
          InkWell(
            onTap: _simpanCepatDariNomorPO,
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: const BoxDecoration(
                  color: Color(0xFF2EBD5A), shape: BoxShape.circle),
              child: Icon(
                // V10: ikon ini MENUNJUKKAN status PO yang dipilih —
                // centang kalau PO ini sudah dicek, save kalau belum.
                // Tap-nya tetap save/update, dan hanya jalan saat revisi
                // (lihat _simpanCepatDariNomorPO di V9).
                _poDicek ? Icons.check_circle : Icons.save,
                size: 18,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 4),
          InkWell(
            onTap: _poTersimpan.isNotEmpty &&
                    (_poTerbukaIndex < 0 || _poTerbukaIndex > 0)
                ? _poSebelumnya
                : null,
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color:
                    _poTersimpan.isNotEmpty &&
                            (_poTerbukaIndex < 0 || _poTerbukaIndex > 0)
                        ? Colors.teal
                        : Colors.grey.shade300,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.chevron_left,
                  size: 18, color: Colors.white),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              _poTersimpan.isEmpty
                  ? 'PO 1/1'
                  : 'PO ${_poTerbukaIndex < 0 ? _poTersimpan.length + 1 : _poTerbukaIndex + 1}/${_poTersimpan.length + 1}',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
            ),
          ),
          InkWell(
            onTap: _poTerbukaIndex >= 0 ? _poBerikutnya : null,
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: _poTerbukaIndex >= 0
                    ? Colors.teal
                    : Colors.grey.shade300,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.chevron_right,
                  size: 18, color: Colors.white),
            ),
          ),
          if (_poDicek) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(
                  color: Colors.teal, borderRadius: BorderRadius.circular(16)),
              child: const Text(
                '✓ Sudah dicek',
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: Colors.white),
              ),
            ),
          ],
        ]),
        // V19: petunjuk cara simpan tanpa tap ikon save.
        const Text(
          'M+ tiap baris, akhiri dengan = — PO tersimpan otomatis, tanpa tap simpan.',
          style: TextStyle(
              fontSize: 11, color: Colors.teal, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
              child: _fieldBorderAtas(
                  label: 'Nama Pelanggan', padat: true, controller: _pelangganC)),
          const SizedBox(width: 8),
          Expanded(
              child: _fieldBorderAtas(
                  label: 'Nomor WA (08...)',
                  controller: _nomorWAC,
                  angka: true,
                  padat: true)),
        ]),
        const SizedBox(height: 6),
        // FIX CPS (chat ini, lingkaran biru): [alamat] — field ketiga.
        // Label 'Alamat' jadi teks border atas seperti nama & WA,
        // dan ikut sinkron 3 arah lewat listener.
        _fieldBorderAtas(label: 'Alamat', padat: true, controller: _alamatC),
        ...[  // V12: baris chip selalu tampil untuk tombol besar +.
          const SizedBox(height: 6),
          // FIX 2026-12-10: tombol hijau + DIPAKU di kanan, di luar
          // daftar chip yang digeser. Dulu + ada di ujung daftar chip,
          // jadi harus geser kanan mentok baru ketemu. Sekarang chip PO
          // saja yang bisa digeser, tombol + selalu kelihatan.
          Row(children: [
            Expanded(
              child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (var pi = 0; pi < _poTersimpan.length; pi++)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(
                    label: Text(
                      '${_poTersimpan[pi]['nomor'] ?? ''} • ${_poTersimpan[pi]['pelanggan'] ?? ''}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: _poTerbukaIndex == pi
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                    backgroundColor: _poTerbukaIndex == pi
                        ? Colors.teal.shade100
                        : Colors.white,
                    onPressed: () => _poKeIndex(pi),
                  ),
                ),
            ]),
              ),
            ),
            const SizedBox(width: 6),
            Tooltip(
                message: 'Tambah barang ke PO ini (buka LS)',
                child: InkWell(
                  // V12/V22: tombol besar + ini satu-satunya jalan nambah
                  // baris ke PO yang sedang dibuka (pola 2). BUKAN tombol
                  // buka PO baru — PO baru lahir dari tap LS (pola 1).
                  // tap -> panel LS terbuka -> pilih barang ->
                  // kembali ke kalkulator -> M+ iterasi -> = selesai.
                  onTap: () {
                    _commitSemuaBarisPO();
                    // V16: kunci target tambah-baris = PO yang statusnya
                    // tampil sekarang (revisi + index-nya). LS dibuka,
                    // M+ iterasi, = nanti menambah baris ke PO ini.
                    _tambahKePoRevisi = _poRevisi;
                    _tambahKePoIndex = _poTerbukaIndex;
                    _onTapTombolKuning('LS');
                  },
                  borderRadius: BorderRadius.circular(22),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(
                      color: Color(0xFF0F766E),
                      shape: BoxShape.circle,
                    ),
                    child: const Center(
                      child: Text(
                        '+',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ],
        if (tampilSaran) ...[
          const SizedBox(height: 4),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.teal.shade200),
            ),
            constraints: const BoxConstraints(maxHeight: 150),
            child: ListView.separated(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: saran.length,
              separatorBuilder: (_, __) =>
                  Divider(height: 1, color: Colors.grey.shade200),
              itemBuilder: (_, si) {
                final m = saran[si];
                return InkWell(
                  onTap: () => _pilihSaranPelanggan(m),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    child: Row(children: [
                      Expanded(
                        child: Text(
                          m['nama'] ?? '',
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.bold),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        (m['wa'] ?? '').isEmpty ? 'tanpa WA' : m['wa']!,
                        style: TextStyle(
                          fontSize: 12,
                          color: (m['wa'] ?? '').isEmpty
                              ? Colors.grey
                              : Colors.teal.shade800,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.north_west,
                          size: 14, color: Colors.grey),
                    ]),
                  ),
                );
              },
            ),
          ),
        ],
        const SizedBox(height: 4),
        Expanded(
          child: n == 0
              ? const Center(
                  child: Text(
                    'Belum ada item - pencet LS pilih barang, lalu ketik qty, lalu M+',
                    textAlign: TextAlign.center,
                  ),
                )
              : ListView.builder(
                  itemCount: n,
                  itemBuilder: (_, i) {
                    final chainPo =
                        _poChain.putIfAbsent(i, () => <Map<String, dynamic>>[]);
                    for (var j = 0; j < chainPo.length; j++) {
                      _chainCtrls.putIfAbsent(
                        'po-$i-chain-$j',
                        () => TextEditingController(
                            text: '${(chainPo[j]['angka'] as num?)?.toDouble() ?? 0}'),
                      );
                    }
                    return _barisItem(
                      index: i,
                      tag: 'po',
                      cNama: _poCtrls['$i-nama']!,
                      cHarga: _poCtrls['$i-harga']!,
                      cSatuan: _poCtrls['$i-satuan']!,
                      cQty: _poCtrls['$i-qty']!,
                      // FIX (chat ini): baris PO tidak lagi pakai
                      // Checkbox _poTerpilih. dicek: false = border
                      // abu-abu, tidak ada lagi seleksi per-baris di PO.
                      // Kiri baris = ikon ganti barang -> LS.
                      dicek: false,
                      onTapIkonGantiBarang: () =>
                          _pilihVarianUntukPo(i),
                      // FIX MR/MRT (chat ini): tap area luar kartu PO
                      // (lingkaran biru) = info MR baris ini.
                      onTapLuar: () => _tampilMrBarisPo(i),
                      onHapus: () => setState(() {
                        ref.read(poProvider.notifier).hapusItem(i);
                        _geserStateBarisSetelahHapus('po', i);
                        final chainBaru = <int, List<Map<String, dynamic>>>{};
                        final tipeBaru = <int, String>{};
                        _poChain.forEach((k, v) {
                          if (k < i) {
                            chainBaru[k] = v;
                          } else if (k > i) {
                            chainBaru[k - 1] = v;
                          }
                        });
                        _tipeHargaPO.forEach((k, v) {
                          if (k < i) {
                            tipeBaru[k] = v;
                          } else if (k > i) {
                            tipeBaru[k - 1] = v;
                          }
                        });
                        _poChain
                          ..clear()
                          ..addAll(chainBaru);
                        _tipeHargaPO
                          ..clear()
                          ..addAll(tipeBaru);
                        _disposeMapCtrls(_poCtrls);
                      }),
                      tampilChain: true,
                      chain: chainPo,
                      chainCtrls: List.generate(chainPo.length,
                          (j) => _chainCtrls['po-$i-chain-$j']!),
                      // MODE STEP KALKULATOR: [+] = buka keypad untuk
                      // mengetik step baru, akhiri M+ (lihat _mulaiModeStep).
                      onChainTambah: () => _mulaiModeStep(i),
                      onChainOps: (j) {
                        setState(() {
                          const opsList = ['x', '÷', '+', '-', 'POT'];
                          final cur = (_poChain[i]!)[j]['ops']?.toString() ??
                              'x';
                          (_poChain[i]!)[j]['ops'] = opsList[
                              (opsList.indexOf(cur) + 1) % opsList.length];
                        });
                        _commitSemuaBarisPO();
                      },
                      onChainHapus: (j) {
                        _commitSemuaBarisPO();
                        setState(() {
                          (_poChain[i]!).removeAt(j);
                          for (var k = 0; k < (_poChain[i]!).length; k++) {
                            _chainCtrls['po-$i-chain-$k']?.text =
                                '${((_poChain[i]!)[k]['angka'] as num?)?.toDouble() ?? 0}';
                          }
                          final keysToDrop = _chainCtrls.keys
                              .where((key) =>
                                  key.startsWith('po-$i-chain-') &&
                                  (int.tryParse(key.split('-').last) ?? -1) >=
                                      (_poChain[i]!).length)
                              .toList();
                          for (final kd in keysToDrop) {
                            _chainCtrls.remove(kd)?.dispose();
                          }
                        });
                      },
                      // V12: edit 1 baris lalu M+ = revisi baris itu.
                      // _commitSemuaBarisPO baca ulang semua controller
                      // dan hitung ulang jumlah tiap baris.
                      onMPlus: () {
                        _poBarisDiedit = -1;
                        // FIX 2026-12-10: M+ kartu = pakai SEMUA isi kotak
                        // baris ini, termasuk Harga & A (Angka Satuan).
                        // Dulu tanpa pecahBaru, A yang diganti (1 -> 6)
                        // diabaikan dan total tidak berubah.
                        _commitSemuaBarisPO(pecahBaru: {i});
                        // V19: M+ kartu = revisi baris; = berikutnya tutup PO.
                        _habisMPlus = true;
                        _poPernahMPlus = true;
                        setState(() {});
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                              content: Text('Baris ${i + 1} direvisi.')),
                        );
                      },
                    );
                  },
                ),
        ),
        const SizedBox(height: 4),
        // FIX MR/MRT (chat ini): tap bar Total Jumlah (lingkaran hijau)
        // = info MRT (grand total + info PO) di layar kalkulator.
        GestureDetector(
          onTap: _tampilMrtPo,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
                color: const Color(0xFF0F766E),
                borderRadius: BorderRadius.circular(8)),
            child: Text(
              'Total Jumlah: ${formatRupiah(total.round())}  |  $n baris',
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11),
            ),
          ),
        ),
      ]),
    );
  }

  PoOrder _poOrderAktif() {
    final po = ref.read(poProvider);
    final namaPelanggan =
        _pelangganC.text.trim().isEmpty ? 'Tanpa Nama' : _pelangganC.text.trim();
    final nomorWA = _nomorWAC.text.trim();
    final idPelanggan = nomorWA.isEmpty ? namaPelanggan : nomorWA;
    final items = <PoItem>[];
    // FIX REVIEW V26 (1.3): SATU sumber total. Dulu nota/PDF memakai
    // harga x qty mentah, sementara arsip memakai _bacaBarisPO()
    // (kena chain). Baris ber-POT tampil penuh di nota tapi diskon
    // di arsip. Sekarang nota memakai harga EFEKTIF = jumlah(chain) /
    // qty, jadi total nota = total arsip = total panel.
    final bacaNota = _bacaBarisPO();
    for (var i = 0; i < po.items.length; i++) {
      final it = po.items[i];
      final satuanBaris =
          (_poCtrls['$i-satuan']?.text.trim().isNotEmpty == true)
              ? _poCtrls['$i-satuan']!.text.trim()
              : it.satuan;
      final jumlahBaris = i < bacaNota.length
          ? (bacaNota[i]['jumlah'] as num?)?.toDouble() ??
              it.qty * it.hargaSatuan
          : it.qty * it.hargaSatuan;
      final qtyBaris = it.qty.toDouble();
      final hargaEfektif = qtyBaris > 0
          ? (jumlahBaris / qtyBaris).round()
          : it.hargaSatuan;
      items.add(
        PoItem(
          namaBarang: it.namaBarang,
          qty: it.qty,
          hargaSatuan: hargaEfektif,
          diskonItem: it.diskonItem,
          kodeBarang: it.kodeBarang,
          variasi: it.variasi,
          satuan: satuanBaris,
          // Keterangan step: dari baris form PO yang sama dengan Subtotal,
          // jadi selalu sinkron dengan step terbaru (auto update).
          keterangan:
              i < bacaNota.length ? keteranganDariBaris(bacaNota[i]) : '',
        ),
      );
    }
    // SEGEL: garam + tanggal dibuat SEKALI per PO aktif, lalu dipakai
    // terus. JANGAN pakai acakGaram() / DateTime.now() langsung tiap
    // dipanggil — _poOrderAktif() dibuat ulang tiap Preview/PDF dibuka,
    // jadi garam + tanggal harus dari _garamAktif / _tanggalAktif supaya
    // nomor faktur tidak berubah-ubah dan segel selalu cocok.
    if (_garamAktif.isEmpty) { _garamAktif = acakGaram(); }
    _tanggalAktif ??= DateTime.now();
    final poBaru = PoOrder(
      id: _nomorPO(),
      tanggal: _tanggalAktif!,
      customer:
          Customer(id: idPelanggan, namaOrang: namaPelanggan, nomorWA: nomorWA),
      items: items,
      diskonTotal: 0,
      ongkir: 0,
      dp: 0,
      catatan: '',
      status: PoStatus.draft,
      kodeAcak: _garamAktif,
    );
    // Segel dari isi PO yang baru jadi.
    return poBaru.copyWith(segel: segelUntuk(poBaru));
  }

  PoOrder? _poTerakhir;

  Future<void> _kirimWA() async {
    final messenger = ScaffoldMessenger.of(context);
    if (poTerbuka) _commitSemuaBarisPO();
    final po = poTerbuka ? _poOrderAktif() : (_poTerakhir ?? _poOrderAktif());
    if (po.items.isEmpty) {
      messenger.showSnackBar(
          const SnackBar(content: Text('PO kosong, isi dulu 1 baris.')));
      return;
    }
    try {
      await shareNotaPdf(po);
    } catch (e) {
      if (!mounted) return;
      messenger
          .showSnackBar(SnackBar(content: Text('Gagal buat nota: $e')));
    }
  }

  void _tampilNota() {
    if (poTerbuka) _commitSemuaBarisPO();
    final po = _poOrderAktif();
    if (po.items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('PO kosong, isi dulu 1 baris.')));
      return;
    }
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: Row(children: [
              const Text('Preview Nota',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const Spacer(),
              IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(ctx)),
            ]),
          ),
          Flexible(
            child: SingleChildScrollView(
              child: NotaPreview(
                po: po,
                onChanged: (u) => setState(() => _poTerakhir = u),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  void _resetKeyboard() {
    _modeKeyboard = 0;
    _ctrlKeyboard = null;
    _qwertyCaps = 1;
    _tagKeyboardAktif = null;
  }

  void _aktifkanField(TextEditingController c, int mode, {String? tag}) {
    if (_tagKeyboardAktif != null && _tagKeyboardAktif != tag) {
      _commitBaris(_tagKeyboardAktif!);
    }
    setState(() {
      _ctrlKeyboard = c;
      _modeKeyboard = mode;
      _tagKeyboardAktif = tag;
      if (mode == 1) _qwertyCaps = 1;
      if (identical(c, _pelangganC) || identical(c, _nomorWAC)) {
        _sembunyiSaranPelanggan = false;
      }
      _sembunyiSaranField = false;
      // V13: tap field baris PO (tag 'po-<index>-...') -> baris itu
      // yang diedit via keypad. Tap field lain -> bukan edit baris PO.
      final tagAktif = tag ?? '';
      if (tagAktif.startsWith('po-')) {
        _poBarisDiedit = int.tryParse(tagAktif.split('-')[1]) ?? -1;
      } else {
        _poBarisDiedit = -1;
      }
    });
  }

  // V19: kotak angka PO/CEK (Harga, Qty, Angka Satuan, chain) hanya
  // terima digit + titik. Tanpa ini, simbol keyboard ('(', ')', '[', ...)
  // bisa nyangkut di Harga jadi "2500000(" dan tampil salah.
  // Tag kotak angka: 'po-0-satuanHarga-harga' (Harga tampil), 'po-0-unit-unit'
  // (Angka Satuan), 'po-0-qty', 'po-0-chain-0', dan yang awalan 'step-'.
  // Satuan ('po-0-satuan') SENGAJA tidak diblokir: isinya huruf (kg/sak).
  bool _tagAngkaPO(String tag) {
    if (!tag.startsWith('po-') && !tag.startsWith('step-')) return false;
    // V20 FIX CI: if dibungkus kurawal (lint
    // curly_braces_in_flow_control_structures) — logika sama.
    if (tag.endsWith('-harga') ||
        tag.endsWith('-qty') ||
        tag.endsWith('-satuanHarga') ||
        tag.endsWith('-unit')) {
      return true;
    }
    return tag.contains('-chain-');
  }

  void _ketikKeyboard(String s) {
    final c = _ctrlKeyboard;
    if (c == null) return;
    // V20 FIX CI: if dibungkus kurawal (lint
    // curly_braces_in_flow_control_structures) — logika sama.
    if (_tagAngkaPO(_tagKeyboardAktif ?? '') &&
        !RegExp(r'^[0-9.]$').hasMatch(s)) {
      return;
    }
    final sel = c.selection;
    final text = c.text;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final baru = text.replaceRange(start, end, s);
    c.value = c.value.copyWith(
        text: baru, selection: TextSelection.collapsed(offset: start + s.length));
    setState(() {
      if (identical(c, _lsCariC)) queryLS = baru;
      if (identical(c, _pelangganC) || identical(c, _nomorWAC)) {
        _sembunyiSaranPelanggan = false;
      }
      _sembunyiSaranField = false;
      if (_modeKeyboard == 1 && _qwertyCaps == 1) _qwertyCaps = 0;
    });
    _autoLengkapiPelanggan();
    _koreksiOtomatis(_tagKeyboardAktif ?? '');
  }

  void _hapusKeyboard() {
    final c = _ctrlKeyboard;
    if (c == null) return;
    final sel = c.selection;
    final text = c.text;
    String baru;
    int pos;
    if (sel.isValid && sel.start != sel.end) {
      baru = text.replaceRange(sel.start, sel.end, '');
      pos = sel.start;
    } else if (sel.isValid && sel.start > 0) {
      baru = text.replaceRange(sel.start - 1, sel.start, '');
      pos = sel.start - 1;
    } else if (text.isNotEmpty) {
      baru = text.substring(0, text.length - 1);
      pos = baru.length;
    } else {
      return;
    }
    c.value = c.value
        .copyWith(text: baru, selection: TextSelection.collapsed(offset: pos));
    setState(() {
      if (identical(c, _lsCariC)) queryLS = baru;
      if (identical(c, _pelangganC) || identical(c, _nomorWAC)) {
        _sembunyiSaranPelanggan = false;
      }
      _sembunyiSaranField = false;
    });
    _autoLengkapiPelanggan();
    _koreksiOtomatis(_tagKeyboardAktif ?? '');
  }

  String _huruf(String k) =>
      _qwertyCaps == 0 ? k.toLowerCase() : k.toUpperCase();

  Widget _tombolKeyboard(
    String label, {
    int flex = 1,
    Color? bg,
    Color? fg,
    VoidCallback? onTap,
    VoidCallback? onLongPress,
  }) {
    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: GestureDetector(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Container(
            height: 44,
            decoration: BoxDecoration(
              color: bg ?? Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.black26),
              boxShadow: const [
                BoxShadow(
                    color: Color(0xFFB8A888), offset: Offset(0, 3), blurRadius: 0)
              ],
            ),
            child: Center(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: fg ?? Colors.black),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _onTapBaskoroKeypad() => _onTapTombolKuning('CEK');

  Widget _tombolBaskoroKeypad() {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(3.0),
        child: GestureDetector(
          onTap: _onTapBaskoroKeypad,
          child: Container(
            height: double.infinity,
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.black26, width: 0.8),
              boxShadow: const [
                BoxShadow(
                    color: Color(0xFFB8A888), offset: Offset(0, 4), blurRadius: 0),
                BoxShadow(
                    color: Colors.white70, offset: Offset(0, -1), blurRadius: 0),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('BSKRO',
                        style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            height: 1.1,
                            letterSpacing: 0.3)),
                    Container(
                        width: 26,
                        height: 1.5,
                        color: Colors.white,
                        margin: const EdgeInsets.symmetric(vertical: 2)),
                    const Text('WCUN',
                        style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            height: 1.1,
                            letterSpacing: 0.3)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _tombolBaskoro(VoidCallback onTap) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            height: 44,
            decoration: BoxDecoration(
              color: Colors.blue.shade400,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.black26),
              boxShadow: const [
                BoxShadow(
                    color: Color(0xFFB8A888), offset: Offset(0, 3), blurRadius: 0)
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('BSKRO',
                        style: TextStyle(
                            fontSize: 8,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            height: 1.1)),
                    Container(
                        width: 26,
                        height: 1.5,
                        color: Colors.white,
                        margin: const EdgeInsets.symmetric(vertical: 2)),
                    const Text('WCUN',
                        style: TextStyle(
                            fontSize: 8,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            height: 1.1)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _barisBaskoro() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      child: GestureDetector(
        onTap: () => setState(() => _modeKeyboard = 1),
        child: Container(
          height: 36,
          decoration: BoxDecoration(
            color: Colors.blue.shade400,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.black26),
          ),
          child: const Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'BASKORO•WINGCHUN',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: Colors.white),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _barisQwerty(List<String> keys) {
    return Expanded(
      child: Row(children: [
        for (final k in keys)
          _tombolKeyboard(_huruf(k), onTap: () => _ketikKeyboard(_huruf(k)))
      ]),
    );
  }

  Widget _keyboardQwerty() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      child: Column(children: [
        if (_saranFieldAktif().isNotEmpty) _stripSaranField(),
        _barisQwerty(['Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P']),
        _barisQwerty(['A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L']),
        Expanded(
          child: Row(children: [
            _tombolKeyboard(
              _qwertyCaps == 2 ? '⇪' : '⇧',
              bg: _qwertyCaps == 0
                  ? Colors.grey.shade300
                  : (_qwertyCaps == 1
                      ? Colors.blue.shade200
                      : Colors.blue),
              fg: _qwertyCaps == 2 ? Colors.white : Colors.black,
              onTap: () => setState(() {
                if (_qwertyCaps == 2) {
                  _qwertyCaps = 0;
                } else {
                  _qwertyCaps = _qwertyCaps == 0 ? 1 : 0;
                }
              }),
              onLongPress: () => setState(() => _qwertyCaps = 2),
            ),
            for (final k in ['Z', 'X', 'C', 'V', 'B', 'N', 'M'])
              _tombolKeyboard(_huruf(k), onTap: () => _ketikKeyboard(_huruf(k))),
            _tombolKeyboard('⌫',
                bg: Colors.grey.shade300, onTap: _hapusKeyboard),
          ]),
        ),
        Expanded(
          child: Row(children: [
            _tombolKeyboard('123',
                bg: Colors.grey.shade300,
                onTap: () => setState(() => _modeKeyboard = 3)),
            _tombolKeyboard('Spasi',
                flex: 3, onTap: () => _ketikKeyboard(' ')),
            _tombolKeyboard('.', onTap: () => _ketikKeyboard('.')),
            _tombolKeyboard('⏎', onTap: () => _ketikKeyboard('\n')),
            _tombolBaskoro(() => setState(() => _modeKeyboard = 0)),
          ]),
        ),
      ]),
    );
  }

  Widget _keyboardSimbol() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      child: Column(children: [
        Expanded(
          child: Row(children: [
            for (final k in ['!', '@', '#', '\$', '%', '^', '&', '*', '(', ')'])
              _tombolKeyboard(k, onTap: () => _ketikKeyboard(k))
          ]),
        ),
        Expanded(
          child: Row(children: [
            for (final k in ['-', '_', '=', '+', '/', '?', ':', ';', "'", '"'])
              _tombolKeyboard(k, onTap: () => _ketikKeyboard(k))
          ]),
        ),
        Expanded(
          child: Row(children: [
            for (final k in ['.', ',', '<', '>', '[', ']', '{', '}'])
              _tombolKeyboard(k, onTap: () => _ketikKeyboard(k)),
            _tombolKeyboard('⌫',
                bg: Colors.grey.shade300, onTap: _hapusKeyboard),
          ]),
        ),
        Expanded(
          child: Row(children: [
            _tombolKeyboard('123',
                bg: Colors.grey.shade300,
                onTap: () => setState(() => _modeKeyboard = 2)),
            _tombolKeyboard('Spasi',
                flex: 3, onTap: () => _ketikKeyboard(' ')),
            _tombolKeyboard('.', onTap: () => _ketikKeyboard('.')),
            _tombolKeyboard('⏎', onTap: () => _ketikKeyboard('\n')),
            _tombolBaskoro(() => setState(() => _modeKeyboard = 0)),
          ]),
        ),
      ]),
    );
  }

  Widget _keyboardAngka() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      child: Column(children: [
        for (final baris in [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9']
        ])
          Expanded(
            child: Row(children: [
              for (final k in baris)
                _tombolKeyboard(k, onTap: () => _ketikKeyboard(k))
            ]),
          ),
        Expanded(
          child: Row(children: [
            _tombolKeyboard('−', onTap: () => _ketikKeyboard('-')),
            _tombolKeyboard('0', onTap: () => _ketikKeyboard('0')),
            _tombolKeyboard('⌫',
                bg: Colors.grey.shade300, onTap: _hapusKeyboard),
          ]),
        ),
        Expanded(
          child: Row(children: [
            _tombolKeyboard('ABC',
                bg: Colors.grey.shade300,
                onTap: () => setState(() => _modeKeyboard = 1)),
            _tombolKeyboard('.', onTap: () => _ketikKeyboard('.')),
            _tombolBaskoro(() => setState(() => _modeKeyboard = 0)),
          ]),
        ),
      ]),
    );
  }

  Widget _areaTombolBawah() {
    if (_modeKeyboard == 1) return _keyboardQwerty();
    if (_modeKeyboard == 2) return _keyboardAngka();
    if (_modeKeyboard == 3) return _keyboardSimbol();
    return Column(children: [
      Expanded(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
          child: Column(children: [
            Expanded(
              child: Row(children: [
                // BACKUP: simpan .bskr. Dulu sempat ganti AC, sekarang
                // AC sudah balik lagi di baris bawah (sebelah ON/C).
                tombol('BACKUP', ikon: Icons.backup, bg: Colors.blue.shade400, fg: Colors.white),
                tombol('MRT', bg: Colors.grey.shade400),
                tombol('M-', bg: Colors.grey.shade400),
                tombol('LS', bg: Colors.orange.shade100, besar: true),
                _tombolBaskoroKeypad(),
                tombol('CPS', bg: Colors.amber, fg: Colors.black),
                tombol('BEP', bg: Colors.pink, fg: Colors.white),
              ]),
            ),
            Expanded(
              child: Row(children: [
                // RESTORE: kembalikan data dari .bskr. Dulu sempat ganti OFF,
                // sekarang OFF sudah balik lagi di sebelahnya (tombol 📴).
                tombol('RESTORE', ikon: Icons.settings_backup_restore, bg: Colors.blue.shade400, fg: Colors.white),
                // FIX OFF BIRU: tombol OFF (yang dilingkari kuning) — HANYA
                // tampilannya yang diubah: background biru #3FA7FF + ikon HP
                // putih + tulisan OFF putih, dibungkus FittedBox biar adaptive
                // (ngikutin ukuran tombol, tidak pecah).
                // Fungsinya TIDAK berubah: tetap hanya tutup aplikasi.
                _tombolOff(),
                tombol('7'),
                tombol('8'),
                tombol('9'),
                tombol('RIW', bg: Colors.grey.shade300),
                tombol('MU', bg: Colors.grey.shade300),
                tombol('MC', bg: Colors.grey.shade300),
              ]),
            ),
            Expanded(
              child: Row(children: [
                tombol('%', bg: Colors.grey.shade300),
                tombol('4'),
                tombol('5'),
                tombol('6'),
                tombol('-', bg: Colors.grey.shade300),
                tombol('÷', bg: Colors.grey.shade300),
                tombol('MR', bg: Colors.grey.shade300),
              ]),
            ),
            Expanded(
              child: Row(children: [
                tombol('+/-', bg: Colors.grey.shade300),
                tombol('1'),
                tombol('2'),
                tombol('3'),
                tombol('+', bg: Colors.grey.shade300),
                tombol('x', bg: Colors.grey.shade300),
                tombol('PO', bg: Colors.teal, fg: Colors.white),
              ]),
            ),
            Expanded(
              child: Row(children: [
                // FIX AC (chat ini): AC balik lagi, duduk sebelah ON/C
                // seperti kalkulator fisik. BACKUP / RESTORE tetap ada.
                tombol('AC', bg: Colors.red.shade400, fg: Colors.white),
                tombol('ON/C', bg: Colors.blue.shade400, fg: Colors.white),
                tombol('0'),
                tombol('00'),
                tombol('.'),
                tombol('=', bg: Colors.blue, fg: Colors.white, besar: true),
                tombol('M+', bg: Colors.green, fg: Colors.white),
                tombol('⌫', bg: Colors.grey.shade300),
              ]),
            ),
          ]),
        ),
      ),
      if (_ctrlKeyboard != null) _barisBaskoro(),
    ]);
  }

  Map<String, dynamic> _parseSatuCPS(String mentah) {
    // CPS LAMBANG: baris berpenanda simbol diurai parser Lambang,
    // baris tanpa penanda tetap format lama di bawah.
    final lambang = parseCpsLambang(mentah);
    var nama = '';
    var varian = '';
    var kode = '';
    var kategori = '';
    var satuan = '';
    double qty = 1;
    double harga = 0;
    double pot = 0;
    if (lambang != null) {
      nama = lambang.nama.isEmpty ? 'Barang' : lambang.nama;
      varian = lambang.varian;
      kode = lambang.kode;
      kategori = lambang.kategori;
      satuan = lambang.satuan;
      qty = lambang.qty;
      harga = lambang.harga;
      pot = lambang.pot;
    } else {
    final teks =
        mentah.replaceAll('`', '').replaceAll(RegExp(r'[Rr][Pp]'), '');
    final nums = RegExp(r'[0-9]+(?:[.,][0-9]+)?')
        .allMatches(teks)
        .map((m) => double.tryParse(m.group(0)!.replaceAll(',', '.')) ?? 0)
        .toList();
    nama = teks.replaceAll(RegExp(r'[0-9]+(?:[.,][0-9]+)?'), ' ');
    nama = nama.replaceAll(RegExp(r'[xX]'), ' ');
    nama = nama.replaceAll(RegExp(r'[^A-Za-z0-9 ]'), ' ');
    nama = nama.replaceAll(RegExp(r' +'), ' ').trim();
    if (nama.isEmpty) nama = 'Barang';
    if (nums.length >= 2) {
      qty = nums[0];
      harga = nums[1];
    } else if (nums.length == 1 && nums[0] > 1000) {
      qty = 1;
      harga = nums[0];
    } else if (nums.length == 1) {
      qty = nums[0];
    }
    // V17 (CPS): kata terakhir adalah SATUAN kalau dikenal.
    // Contoh: "paku 3 kilo" -> nama "paku", satuan "kilo".
    // "bendrat 10" -> nama "bendrat", satuan "" (kosong, bisa diisi).
    // "semen 2 sak 50000" -> nama "semen", qty 2, harga 50000, satuan "sak".
    // Kata yang bukan satuan (misal "cat tembok") tetap jadi nama.
    final kataNama = nama.split(' ').where((w) => w.isNotEmpty).toList();
    if (kataNama.length > 1) {
      final terakhir = kataNama.last.toLowerCase();
      final dikenal = daftarSatuan.contains(terakhir) ||
          daftarBarang.any((b) =>
              '${b['satuan'] ?? ''}'.toLowerCase() == terakhir ||
              ((b['satuanList'] as List?) ?? []).any((x) =>
                  '${(x as Map)['satuan'] ?? ''}'.toLowerCase() == terakhir));
      if (dikenal) {
        satuan = kataNama.last;
        kataNama.removeLast();
        nama = kataNama.join(' ');
      }
    }
    }
    final kunci = nama.toLowerCase();
    Map<String, dynamic>? barangAlias;
    if (_aliasCopas.containsKey(kunci)) {
      final kodeAlias = _aliasCopas[kunci]!;
      for (final b in daftarBarang) {
        if ('${b['kode']}'.toLowerCase() == kodeAlias.toLowerCase()) {
          barangAlias = b;
          break;
        }
      }
    }
    if (barangAlias == null) {
      for (final b in daftarBarang) {
        if ('${b['nama']}'.toLowerCase() == kunci) {
          barangAlias = b;
          _aliasCopas[kunci] = '${b['kode']}';
          _db.simpanAliasCopas(namaCopas: kunci, kodeBarang: '${b['kode']}');
          break;
        }
      }
    }
    // V17 (CPS): harga default NOL. Dulu di sini harga diisi otomatis
    // dari harga master barang / hargaAcuan kalau 0 — itu dihapus.
    // Baris CPS tampil [ 0 ] x [ qty ] [ satuan ], harga diisi manual
    // di field Harga baris itu (bisa diedit, seperti form tambah barang).
    // Alias di atas tetap disimpan (untuk pemetaan nama), tapi TIDAK
    // lagi dipakai untuk mengisi harga.
    return {
      'nama': nama,
      'varian': varian,
      'qty': qty,
      'harga': harga,
      'satuan': satuan,
      'kode': kode,
      'kategori': kategori,
      'pot': pot,
      'dariCps': true,
    };
  }

  final List<Map<String, dynamic>> daftarBarang = [];
  String queryLS = '';
  final kodeCtrl = TextEditingController();
  final namaCtrl = TextEditingController();
  String kategoriPilih = '';
  final List<String> listKategori = ['Semen', 'Besi', 'Cat', 'Keramik', 'Pipa'];
  final kategoriBaruCtrl = TextEditingController();
  final unitCtrl = TextEditingController();
  final harga1Ctrl = TextEditingController();
  final List<TextEditingController> varianCtrls = [TextEditingController()];
  final List<TextEditingController> hargaCtrls = [TextEditingController()];
  List<List<SatuanItem>> satuanPerVarian = [
    [
      SatuanItem(
          satuan: '',
          dasar: true,
          qty: '',
          isi: '',
          op: 'x',
          nominal: '',
          satuanBaru: '')
    ]
  ];
  List<SatuanItem> _satuanBaruKosong() => [
        SatuanItem(
            satuan: '',
            dasar: true,
            qty: '',
            isi: '',
            op: 'x',
            nominal: '',
            satuanBaru: '')
      ];
  List<Map<String, dynamic>> _satuanGabunganMap() =>
      satuanPerVarian.expand((g) => g.map((x) => x.toMap())).toList();
  final Set<String> daftarSatuan = {'sak', 'kg', 'kilo', 'm', 'pcs'};

  void tambahKeDaftarSatuan(String nama) {
    final v = nama.trim().toLowerCase();
    if (v.isEmpty) return;
    daftarSatuan.add(v);
  }

  InputDecoration dec(String hint, {String? prefix}) {
    return InputDecoration(
      hintText: hint,
      prefixText: prefix,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
      border: const OutlineInputBorder(),
    );
  }

  List<SatuanItem> satuanList = [
    SatuanItem(
        satuan: '',
        dasar: true,
        qty: '',
        isi: '',
        op: 'x',
        nominal: '',
        satuanBaru: ''),
  ];
  String modeHitung = 'PEMBULATAN';
  int desimal = 0;
  final List<Map<String, dynamic>> steps = [];

  double get hargaAcuan {
    if (_hargaAcuanVarian != null && _hargaAcuanVarian! > 0) {
      return _hargaAcuanVarian!;
    }
    if (barangDipilih != null) {
      return double.tryParse("${barangDipilih!["harga1"]}") ?? 0;
    }
    return 0;
  }

  double get manual => double.tryParse(_stripBacktick(layar)) ?? 0;

  double get hargaAktifKalkulator {
    final l = manual;
    if (_hargaLayarDiubah && l > 0) return l;
    return hargaAcuan;
  }

  double get persen {
    if (hargaAcuan == 0) return 0;
    final current = hargaAktifKalkulator;
    if (current == 0) return 0;
    return ((current - hargaAcuan) / hargaAcuan) * 100;
  }

  Color warnaSaran() {
    if (hargaAcuan == 0) return Colors.black;
    if (hargaAktifKalkulator == 0) return Colors.black;
    if (persen < -20) return const Color(0xFFB71C1C);
    if (persen < 0) return Colors.red;
    if (persen < 5) return const Color(0xFFB58900);
    if (persen < 15) return Colors.blue;
    return Colors.green;
  }


  String _stripBacktick(String s) => s
      .replaceAll('`', '')
      .replaceAll('Rp', '')
      .replaceAll(' ', '')
      .replaceAll(',', '')
      .trim();

  double _parseLayar() => double.tryParse(_stripBacktick(layar)) ?? 0;

  String _groupBacktick(String s) {
    if (s == 'E' || s.isEmpty) return s;
    var neg = false;
    if (s.startsWith('-')) {
      neg = true;
      s = s.substring(1);
    }
    var dotParts = s.split('.');
    var integer = dotParts[0].replaceAll(RegExp(r'[^0-9]'), '');
    if (integer.isEmpty) integer = '0';
    var rev = integer.split('').reversed.toList();
    var grouped = <String>[];
    for (var i = 0; i < rev.length; i++) {
      if (i > 0 && i % 3 == 0) grouped.add('`');
      grouped.add(rev[i]);
    }
    var hasil = grouped.reversed.join('');
    if (dotParts.length > 1 && dotParts[1].isNotEmpty) {
      hasil = '$hasil.${dotParts[1]}';
    }
    return neg ? '-$hasil' : hasil;
  }

  String _layarAtasCasio() {
    if (ekspresi.isEmpty) return '';
    var e = ekspresi.replaceAll('`', '');
    if (e.length > 14) e = e.substring(e.length - 14);
    return e;
  }

  String _layarBawahCasio() {
    var bersih = _stripBacktick(layar);
    if (bersih == 'E' || bersih.isEmpty) return bersih;
    var parts = bersih.split('.');
    var integer = parts[0].replaceAll('-', '');
    if (integer.length > 12) {
      var neg2 = bersih.startsWith('-') ? '-' : '';
      var digits = integer + (parts.length > 1 ? parts[1] : '');
      var mantissa = '${digits[0]}.${digits.substring(1, 10)}';
      var eksponen = integer.length - 1;
      return '$neg2$mantissa $eksponen';
    }
    return _groupBacktick(bersih);
  }

  // Baris PO yang sedang di-tap: baris yang field-nya lagi aktif di keyboard.
  int _barisPoTap() {
    final po = ref.read(poProvider);
    if (_ctrlKeyboard == null) return -1;
    for (var i = 0; i < po.items.length; i++) {
      if (identical(_ctrlKeyboard, _poCtrls['$i-nama']) ||
          identical(_ctrlKeyboard, _poCtrls['$i-harga']) ||
          identical(_ctrlKeyboard, _poCtrls['$i-satuan']) ||
          identical(_ctrlKeyboard, _poCtrls['$i-qty']) ||
          identical(_ctrlKeyboard, _pecahCtrls['po-$i-satuanHarga']) ||
          identical(_ctrlKeyboard, _pecahCtrls['po-$i-unit'])) {
        return i;
      }
      for (var j = 0; j < (_poChain[i] ?? []).length; j++) {
        if (identical(_ctrlKeyboard, _chainCtrls['po-$i-chain-$j'])) return i;
      }
    }
    return -1;
  }

  // Subtotal baris PO: qty x acuan, lalu rantai step (x/÷/+/-/POT).
  // Acuan = satuan ÷/x angkaSatuan, sama seperti rumus _bacaBarisPO.
  double _jumlahBarisPo(int i) {
    // V21 SATU SUMBER: subtotal tampil = subtotal simpan = _bacaBarisPO().
    // Dulu tampil dihitung dari kotak pecah (_acuanDariOp) sedangkan simpan
    // dari [Harga] — angkanya bisa beda dan [Harga] kelihatan berubah.
    // Sekarang tampil pakai [Harga] yang diketik + chain di kotaknya.
    final po = ref.read(poProvider);
    if (i < 0 || i >= po.items.length) return 0;
    final rows = _bacaBarisPO();
    if (i < 0 || i >= rows.length) return 0;
    return ((rows[i]['jumlah'] as num?)?.toDouble() ?? 0);
  }

  // Teks bawah layar: satuan + preview total baris PO yang di-tap.
  // Kalau tidak ada baris yang di-tap, tampilkan barang yang dipilih dari LS.
  String _teksBarisTapLayar() {
    // FIX MR/MRT (chat ini): bawah layar ikut mode MR / MRT.
    // MRT: WA • alamat. MR: qty satuan × harga. Tanpa label tambahan.
    // Kosong = '-' supaya posisi layar tidak loncat.
    if (_mrtInfoAktif) {
      final wa = _nomorWAC.text.trim();
      final al = _alamatC.text.trim();
      return '${wa.isEmpty ? '-' : wa} • ${al.isEmpty ? '-' : al}';
    }
    if (_mrIndex >= 0 && _mrJumlahBarisAktif() > 0) {
      final b = _mrBarisAktif();
      final qtyB = (b['qty'] as num?)?.toDouble() ?? 0;
      final hargaB = (b['harga'] as num?)?.toDouble() ?? 0;
      return '${formatHasil(qtyB)} ${b['satuan']} × ${formatRupiah(hargaB.round())}';
    }
    final idx = _barisPoTap();
    if (idx >= 0) {
      final satuan = (_poCtrls['$idx-satuan']?.text ?? '').trim();
      return '${satuan.isEmpty ? 'pcs' : satuan} • ${formatRupiah(_jumlahBarisPo(idx).round())}';
    }
    if (barangDipilih == null) return 'Belum pilih barang';
    return "${barangDipilih!["nama"]} (${formatRupiah(int.tryParse("${barangDipilih!["harga1"]}") ?? 0)})";
  }

  String formatHasil(double v) {
    if (v.isNaN || v.isInfinite) return 'E';
    String mentah;
    if (modeHitung == 'ORIGINAL') {
      mentah = v.toStringAsFixed(desimal);
    } else if (modeRound == 'CUT') {
      final p = desimal == 0 ? 1.0 : _pow10(desimal);
      final potong = (v * p).truncate() / p;
      mentah = desimal == 0
          ? potong.round().toString()
          : potong.toStringAsFixed(desimal);
    } else if (modeRound == 'F') {
      mentah = _buangNolBelakang(v.toStringAsFixed(6));
    } else if (desimal == 0) {
      mentah = v.round().toString();
    } else {
      mentah = v.toStringAsFixed(desimal);
    }
    return _groupBacktick(mentah);
  }

  double _pow10(int n) {
    double r = 1;
    for (int i = 0; i < n; i++) {
      r *= 10;
    }
    return r;
  }

  String _buangNolBelakang(String s) {
    if (!s.contains('.')) return s;
    while (s.endsWith('0')) {
      s = s.substring(0, s.length - 1);
    }
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
    return s.isEmpty ? '0' : s;
  }

  double? hitungDasar(double a, String o, double b) {
    if (o == '+') return a + b;
    if (o == '-') return a - b;
    if (o == 'x') return a * b;
    if (o == '÷' || o == '/') {
      if (b == 0) return null;
      return a / b;
    }
    return b;
  }

  double hitungNominal(SatuanItem s, {String? hargaTeks}) {
    final qty = double.tryParse(s.qtyCtrl.text) ?? 1;
    final isi = double.tryParse(s.isiCtrl.text) ?? 1;
    final hargaForm = double.tryParse(
            (hargaTeks ?? harga1Ctrl.text).replaceAll(RegExp(r'[^0-9]'), '')) ??
        0;
    final harga = hargaForm > 0 ? hargaForm : hargaAcuan;
    if (s.dasar) return harga * qty;
    if (s.op == '÷') {
      if (isi == 0) return 0;
      return qty * (harga / isi);
    }
    return qty * harga * isi;
  }

  void refreshNominal(SatuanItem s, {String? hargaTeks}) {
    if (s.nominalManual) return;
    final hasil = hitungNominal(s, hargaTeks: hargaTeks);
    s.nominalCtrl.text = hasil.toStringAsFixed(0);
  }

  void syncUnitDariDasar({int? grup}) {
    final list =
        satuanPerVarian[(grup ?? 0).clamp(0, satuanPerVarian.length - 1)];
    final dasar =
        list.firstWhere((x) => x.dasar == true, orElse: () => list.first);
    unitCtrl.text = dasar.namaCtrl.text;
  }

  String teksRumusSatuan(SatuanItem s, {String? hargaTeks}) {
    final qty = s.qtyCtrl.text.isEmpty ? '1' : s.qtyCtrl.text;
    final isi = s.isiCtrl.text.isEmpty ? '1' : s.isiCtrl.text;
    final satuanBiru = s.namaCtrl.text;
    final unitHijau =
        s.satuanBaruCtrl.text.isEmpty ? satuanBiru : s.satuanBaruCtrl.text;
    final infoHasil = hitungNominal(s, hargaTeks: hargaTeks);
    if (s.dasar) {
      return '$qty $satuanBiru = ${formatRupiah(infoHasil.round())}  (info)';
    }
    return '$qty $satuanBiru ${s.op} $isi $unitHijau = ${formatRupiah(infoHasil.round())}  (info)';
  }

  void dialogBabe() {
    final namaBarang = barangDipilih == null
        ? 'Belum pilih barang (pencet LS)'
        : "${barangDipilih!["nama"]}";
    final acuan = hargaAcuan;
    final nilaiManual = hargaAktifKalkulator;
    final warna = warnaSaran();
    final namaWarna = warna == Colors.black
        ? 'HITAM - belum ada acuan'
        : warna == const Color(0xFFB71C1C)
            ? 'MERAH TUA - rugi besar'
            : warna == Colors.red
                ? 'MERAH - rugi'
                : warna == const Color(0xFFB58900)
                    ? 'KUNING - waspada'
                    : warna == Colors.blue
                        ? 'BIRU - untung kecil'
                        : 'HIJAU - untung';
    final bep = acuan > 0 ? acuan * 1.1 : 0.0;
    final totalStep = steps.fold<double>(
        0, (a, x) => a + ((x['jumlah'] as num?)?.toDouble() ?? 0));
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('BABE•INFO - Dialog Uni'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Barang: $namaBarang',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.bold)),
              Text('Unit Biru (auto sama): ${unitCtrl.text}',
                  style: const TextStyle(fontSize: 11)),
              const Divider(),
              Text(
                "Layar: $layar | Acuan: ${acuan == 0 ? "---" : formatRupiah(acuan.round())} | Persen: ${acuan == 0 || nilaiManual == 0 ? "---" : "${persen.toStringAsFixed(1)}%"}",
                style: TextStyle(fontSize: 11, color: warna),
              ),
              Text(
                'Warna: $namaWarna | BEP: ${bep == 0 ? '---' : formatRupiah(bep.round())} | Memori: ${formatRupiah(memori.round())}',
                style: const TextStyle(fontSize: 11),
              ),
              const Divider(),
              const Text('SATUAN - Biru = dasar, Hijau = satuan baru',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Colors.grey)),
              for (var gi = 0; gi < satuanPerVarian.length; gi++) ...[
                if (satuanPerVarian.length > 1)
                  Text(
                    'Varian ${gi + 1} • Harga ${gi + 1} = ${formatRupiah(double.tryParse(hargaCtrls[gi].text.replaceAll(RegExp(r'[^0-9]'), ''))?.round() ?? 0)}',
                    style: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                for (var x in satuanPerVarian[gi])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      "${teksRumusSatuan(x, hargaTeks: hargaCtrls[gi].text)}${x.nominalManual ? " • NOMINAL MANUAL" : " • NOMINAL AUTO"}",
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
              ],
              const Divider(),
              const Text('CEK - STEP (riwayat hitung Casio)',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Colors.grey)),
              if (steps.isEmpty)
                const Text('Belum ada step.', style: TextStyle(fontSize: 11)),
              ...steps.asMap().entries.map((e) => Text(
                    "${e.key + 1}. ${e.value["rumus"] ?? e.value["item"]}",
                    style: const TextStyle(fontSize: 11),
                  )),
              if (steps.isNotEmpty)
                Text('Total step: ${formatRupiah(totalStep.round())}',
                    style: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.bold)),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Tutup'))
        ],
      ),
    );
  }

  void refreshSemuaNominal() {
    for (var gi = 0; gi < satuanPerVarian.length; gi++) {
      for (var s in satuanPerVarian[gi]) {
        refreshNominal(s, hargaTeks: hargaCtrls[gi].text);
      }
    }
  }

  void _inputAngka(String t) {
    _habisMPlus = false;
    _hargaLayarDiubah = true;
    if (adaError) {
      layar = '0';
      ekspresi = '';
      akumulator = 0;
      opPending = '';
      op = '';
      adaError = false;
      entryBaru = true;
    }
    layar = _stripBacktick(layar);
    if (entryBaru) {
      layar = (t == '.') ? '0.' : t;
      entryBaru = false;
      adaQtyHitung = false;
    } else {
      if (t == '.' && layar.contains('.')) return;
      if (layar.replaceAll('-', '').replaceAll('.', '').length >= 12) return;
      if (layar == '0' && t != '.') {
        layar = t;
      } else {
        layar += t;
      }
    }
    layar = _groupBacktick(layar);
  }

  void _inputOperator(String t) {
    _habisMPlus = false;
    if (adaError) return;
    // FIX POT + / - : hasil POT sudah final (misal 500 + POT 2 = 510).
    // Operator berikutnya harus pakai 510 sebagai akumulator baru, bukan 500 + 510 lagi.
    if (_potMenunggu && _potFinal) {
      final curPot = double.tryParse(_stripBacktick(layar)) ?? 0;
      akumulator = curPot;
      angka1 = curPot;
      _potMenunggu = false;
      _potPersenTeks = '';
      _potFinal = false;
      _potModePlusMinus = false;
      _potOp = '';
      opPending = t;
      op = t;
      ekspresi = '${formatHasil(akumulator)} $t';
      entryBaru = true;
      return;
    }
    final cur = double.tryParse(_stripBacktick(layar)) ?? 0;
    if (opPending.isNotEmpty && entryBaru) {
      opPending = t;
      op = t;
      ekspresi = '${formatHasil(akumulator)} $t';
      entryBaru = true;
      return;
    }
    if (opPending.isNotEmpty && !entryBaru) {
      final h = hitungDasar(akumulator, opPending, cur);
      if (h == null) {
        layar = 'E';
        adaError = true;
        return;
      }
      akumulator = h;
      angka1 = h;
      layar = formatHasil(h);
    } else if (opPending.isEmpty) {
      akumulator = cur;
      angka1 = cur;
      qtyHitung = cur;
      adaQtyHitung = true;
    }
    opPending = t;
    op = t;
    ekspresi = '${formatHasil(akumulator)} $t';
    entryBaru = true;
  }

  void _inputSamaDengan() {
    if (adaError) return;
    if (_habisMPlus) {
      _habisMPlus = false;
      _akhiriSatuPO();
      return;
    }
    // FIX POT: tap = setelah POT yang sudah final tidak boleh ngapa-ngapain lagi,
    // karena hasil diskon sudah di layar. Tanpa ini, = akan mengulang lastOp
    // (misal 588.000 x 300 = 176.400.000).
    if (_potMenunggu && (_potFinal || opPending.isEmpty)) {
      _potMenunggu = false;
      _potPersenTeks = '';
      _potFinal = false;
      _potModePlusMinus = false;
      _potOp = '';
      opPending = '';
      lastOp = '';
      entryBaru = true;
      return;
    }
    final cur = double.tryParse(_stripBacktick(layar)) ?? 0;
    double a, b;
    String o;
    if (opPending.isNotEmpty) {
      a = akumulator;
      b = cur;
      o = opPending;
      lastOp = o;
      lastAngka2 = b;
    } else if (lastOp.isNotEmpty) {
      a = cur;
      b = lastAngka2;
      o = lastOp;
    } else if (_poPernahMPlus &&
        ref.read(poProvider).items.isNotEmpty) {
      // V19: = yang tidak akan menghitung apa-apa (tidak ada op gantung,
      // tidak ada lastOp) TAPI ada baris PO yang sudah di-M+ -> tutup PO.
      // Menyelamatkan alur LS -> M+ -> (kepencet angka dulu) -> = : PO
      // tetap tersimpan 1x tanpa harus tap ikon save.
      _akhiriSatuPO();
      return;
    } else {
      return;
    }
    final h = hitungDasar(a, o, b);
    if (h == null) {
      layar = 'E';
      ekspresi = '${formatHasil(a)} $o ${formatHasil(b)} = E';
      adaError = true;
      return;
    }
    ekspresi = '${formatHasil(a)} $o ${formatHasil(b)} = ${formatHasil(h)}';
    final hargaB = barangDipilih == null
        ? -1.0
        : (double.tryParse('${barangDipilih!["harga1"]}') ?? -1);
    final hargaStep = (hargaB >= 0 && b == hargaB)
        ? b
        : (hargaB >= 0 && a == hargaB)
            ? a
            : a;
    final qtyStep = (hargaB >= 0 && b == hargaB)
        ? a
        : (hargaB >= 0 && a == hargaB)
            ? b
            : b;
    _qtyMPlus = qtyStep;
    final namaB = barangDipilih == null ? '' : '${barangDipilih!["nama"]} : ';
    steps.add({
      'item': '$namaB$ekspresi',
      'rumus': ekspresi,
      'harga': hargaStep,
      'qty': qtyStep,
      'jumlah': h,
      'chain': <Map<String, dynamic>>[],
    });
    akumulator = h;
    angka1 = h;
    layar = formatHasil(h);
    opPending = '';
    op = '';
    entryBaru = true;
    // POT sudah dipakai oleh hitungan = ini (misal 2000 x 294). Bersihkan modenya.
    _potMenunggu = false;
    _potPersenTeks = '';
    _potFinal = false;
    _potModePlusMinus = false;
    _potOp = '';
  }

  // ATURAN PO BARU (V9) — = sesudah M+ = PENUTUP PO, bukan cuma hitung.
  // LS -> pilih barang -> M+ iterasi -> = : PO tersimpan dengan nomor
  // yang tampil sekarang. PO berikutnya otomatis nomor +1, tanpa tap
  // chip PO Baru (chip itu dihapus). Kalau yang ditutup PO revisi, PO itu
  // di-UPDATE (nomor sama), lalu nomor berikutnya juga naik ke max + 1.
  // Sebelumnya fungsi ini TIDAK pernah memanggil _simpanPO — PO cuma
  // disimpan sebagai draf, tidak pernah masuk arsip. Itu sebabnya nomor
  // tidak pernah iterasi 001 -> 002 sendiri.
  Future<void> _akhiriSatuPO() async {
    if (_sedangAkhiriPO) return;
    _sedangAkhiriPO = true;
    _habisMPlus = false;
    _poPernahMPlus = false;
    try {
      // V16: kalau = ini menutup rangkaian yang diawali tap + besar,
      // kembalikan status PO ke yang dipotret saat + ditekan, supaya
      // _simpanPO meng-UPDATE nomor PO itu (tambah baris), bukan
      // membuat PO baru. Kunci sudah dihapus kalau pengguna sempat
      // pindah PO lewat chip / _muatPO / _siapkanPOBaru.
      // FIX REVIEW V26 (2.10): cek kosong DULU, baru ubah flag revisi.
      // Dulu flag _poRevisi/_poTerbukaIndex diubah sebelum cek kosong,
      // jadi PO kosong yang gagal ditutup tetap meninggalkan state
      // revisi kotor.
      _commitSemuaBarisPO();
      if (_bacaBarisPO().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('PO kosong, M+ dulu 1 baris.')),
        );
        return;
      }
      if (_tambahKePoRevisi) {
        _poRevisi = true;
        _poTerbukaIndex = _tambahKePoIndex;
      }
      final nomorSelesai = _nomorPO();
      final wasRevisi = _poRevisi;
      // FIX REVIEW V26 (1.5): kalau simpan gagal, jangan tampilkan
      // 'PO selesai' dan jangan tutup PO — data masih di layar.
      if (!await _simpanPO()) return;
      if (wasRevisi) {
        var maxNomor = 0;
        for (final pp in _poTersimpan) {
          final n = (pp['nomorInt'] as num?)?.toInt() ?? 0;
          if (n > maxNomor) maxNomor = n;
        }
        _poNomor = maxNomor + 1;
        _poTerbukaIndex = -1;
      }
      if (!mounted) return;
      setState(() {
        poTerbuka = false;
        _tombolKuningAktif = '';
        _resetKeyboard();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'PO $nomorSelesai selesai - PO berikutnya ${_nomorPO()}'),
        ),
      );
    } finally {
      _sedangAkhiriPO = false;
    }
  }

  void _inputPersen() {
    if (adaError) return;
    final cur = double.tryParse(_stripBacktick(layar)) ?? 0;
    double h;
    if (opPending == '+') {
      h = akumulator + (akumulator * cur / 100);
    } else if (opPending == '-') {
      h = akumulator - (akumulator * cur / 100);
    } else if (opPending == 'x') {
      h = akumulator * cur / 100;
    } else if (opPending == '÷' || opPending == '/') {
      if (cur == 0) {
        layar = 'E';
        adaError = true;
        return;
      }
      h = akumulator / (cur / 100);
    } else {
      h = cur / 100;
    }
    ekspresi = opPending.isEmpty
        ? '$cur% = ${formatHasil(h)}'
        : '${formatHasil(akumulator)} $opPending $cur% = ${formatHasil(h)}';
    steps.add({
      'item': ekspresi,
      'rumus': ekspresi,
      'harga': akumulator,
      'qty': cur,
      'jumlah': h,
    });
    layar = formatHasil(h);
    akumulator = h;
    angka1 = h;
    opPending = '';
    op = '';
    entryBaru = true;
  }

  double _angkaLayar() => _parseLayar();

  void _pencetTaxPlus() {
    final v = _angkaLayar();
    final pajak = v * tarifPajak / 100;
    layar = formatHasil(v + pajak);
    ekspresi =
        '${formatHasil(v)} TAX+ $tarifPajak% = ${formatHasil(v + pajak)}';
    steps.add({
      'item': ekspresi,
      'rumus': ekspresi,
      'harga': v,
      'qty': tarifPajak,
      'jumlah': v + pajak,
    });
    entryBaru = true;
  }

  void _pencetTaxMin() {
    final v = _angkaLayar();
    final bersih = v / (1 + tarifPajak / 100);
    layar = formatHasil(bersih);
    ekspresi =
        '${formatHasil(v)} TAX- $tarifPajak% = ${formatHasil(bersih)}';
    steps.add({
      'item': ekspresi,
      'rumus': ekspresi,
      'harga': v,
      'qty': tarifPajak,
      'jumlah': bersih,
    });
    entryBaru = true;
  }

  void _setTax() {
    final v = _angkaLayar();
    if (v >= 0 && v <= 100) {
      tarifPajak = v;
      ekspresi = 'SET TAX = ${formatHasil(v)}%';
      layar = formatHasil(v);
      entryBaru = true;
    }
  }

  void _pencetCost() {
    laciCost = _angkaLayar();
    ekspresi = 'COST = ${formatHasil(laciCost)}';
    entryBaru = true;
    _hitungCSM();
  }

  void _pencetSell() {
    laciSell = _angkaLayar();
    ekspresi = 'SELL = ${formatHasil(laciSell)}';
    entryBaru = true;
    _hitungCSM();
  }

  void _pencetMargin() {
    final v = _angkaLayar();
    if (v > 0 && v < 100) {
      laciMargin = v;
      ekspresi = 'MARGIN = ${formatHasil(v)}%';
      entryBaru = true;
      _hitungCSM();
    }
  }

  // POT = Step diskon di kalkulator. Alur: [angka di layar] -> tap POT -> ketik % -> layar LANGSUNG
  // jadi angka terdiskon (auto, sebelum M+ / M-). Tap POT 2x = batalkan mode POT.
  void _pencetPot() {
    if (_potMenunggu) {
      // CHAIN POT: POT sudah ada persennya (misal POT 20 sudah jadi 6000).
      // Tap POT lagi BUKAN batal, tapi POT berikutnya dari hasil itu.
      // Contoh: 5000 + POT 20 POT 20 -> 6000 -> 7200 (tanpa perlu tap + lagi).
      // Batal hanya kalau POT ditekan 2x berturut-turut TANPA ketik persen sama sekali.
      if (_potPersenTeks.isNotEmpty) {
        final hasilSekarang = _angkaLayar();
        _angkaSebelumPot = hasilSekarang;
        _potPersenTeks = '';
        // _potOp / _potModePlusMinus / _potFinal dipertahankan:
        // arah + / - yang sama dipakai lagi untuk POT berikutnya.
        // Kalau POT sebelumnya mode standalone, POT berikutnya juga standalone.
        ekspresi =
            '${formatHasil(hasilSekarang)} - POT ...% : ketik % lagi untuk rantai';
        entryBaru = true;
        return;
      }
      _potMenunggu = false;
      _potPersenTeks = '';
      _potFinal = false;
      _potModePlusMinus = false;
      _potOp = '';
      layar = formatHasil(_angkaSebelumPot);
      ekspresi = 'POT dibatalkan';
      return;
    }
    // FIX POT + / - : POT ditekan tepat setelah + / - (belum ada angka kedua).
    // Persen harus dihitung dari akumulator, bukan dari angka layar.
    // Contoh: 500 + POT 2 -> 500 + (500 x 2%) = 510, bukan 500 + 490.
    _potModePlusMinus = (opPending == '+' || opPending == '-') && entryBaru;
    _potOp = _potModePlusMinus ? opPending : '';
    // Final = POT ditekan saat belum ada angka kedua (tepat setelah operator)
    // atau tanpa operator sama sekali (500 POT 2). Hasilnya sudah final.
    // Tidak final = ada angka kedua dulu (2000 x 300 POT 2), = masih harus hitung 2000 x 294.
    _potFinal = entryBaru || opPending.isEmpty;
    _angkaSebelumPot = _potModePlusMinus ? akumulator : _angkaLayar();
    _potMenunggu = true;
    _potPersenTeks = '';
    ekspresi =
        '${formatHasil(_angkaSebelumPot)} - POT ...% : ketik % lalu M+ / M- / =';
    entryBaru = true;
  }

  // Ketikan angka saat mode POT: angka itu adalah %, layar langsung menampilkan angka terdiskon.
  // Contoh: sebelum POT 300`000, ketik 1 -> 297`000, ketik 0 (jadi 10%) -> 270`000.
  void _inputAngkaPot(String t) {
    if (t == '.' && _potPersenTeks.contains('.')) return;
    if (t != '.' && _potPersenTeks.replaceAll('.', '').length >= 5) return;
    _potPersenTeks += t;
    final persen = ((double.tryParse(_potPersenTeks) ?? 0).clamp(0, 100)).toDouble();
    double hasilPot;
    if (_potModePlusMinus && _potOp == '+') {
      // 500 + POT 2% = 500 + 10 = 510
      hasilPot = _angkaSebelumPot + (_angkaSebelumPot * persen / 100);
      ekspresi =
          '${formatHasil(_angkaSebelumPot)} + POT ${formatHasil(persen)}% = ${formatHasil(hasilPot)}';
    } else if (_potModePlusMinus && _potOp == '-') {
      // 500 - POT 2% = 500 - 10 = 490
      hasilPot = _angkaSebelumPot - (_angkaSebelumPot * persen / 100);
      ekspresi =
          '${formatHasil(_angkaSebelumPot)} - POT ${formatHasil(persen)}% = ${formatHasil(hasilPot)}';
    } else {
      // Mode lama, tetap dipertahankan: diskon dari angka layar.
      // 500 POT 2 = 490 | 2000 x 300 POT 2 -> 300 jadi 294, = hitung 2000 x 294.
      hasilPot = _angkaSebelumPot * (1 - (persen / 100));
      ekspresi =
          '${formatHasil(_angkaSebelumPot)} - POT ${formatHasil(persen)}% = ${formatHasil(hasilPot)}';
    }
    layar = formatHasil(hasilPot);
    entryBaru = false;
  }

  void _hitungCSM() {
    if (laciCost > 0 && laciMargin > 0 && laciMargin < 100 && laciSell == 0) {
      laciSell = laciCost / (1 - laciMargin / 100);
      layar = formatHasil(laciSell);
      ekspresi = 'SELL = COST / (1 - MARGIN) = ${formatHasil(laciSell)}';
    } else if (laciSell > 0 &&
        laciMargin > 0 &&
        laciMargin < 100 &&
        laciCost == 0) {
      laciCost = laciSell * (1 - laciMargin / 100);
      layar = formatHasil(laciCost);
      ekspresi = 'COST = SELL x (1 - MARGIN) = ${formatHasil(laciCost)}';
    } else if (laciCost > 0 && laciSell > 0 && laciSell != laciCost) {
      laciMargin = (laciSell - laciCost) / laciSell * 100;
      layar = formatHasil(laciMargin);
      ekspresi = 'MARGIN = (SELL - COST) / SELL = ${formatHasil(laciMargin)}%';
    }
    if (laciCost > 0 || laciSell > 0 || laciMargin > 0) {
      steps.add({
        'item': ekspresi,
        'rumus': ekspresi,
        'harga': laciCost,
        'qty': laciMargin,
        'jumlah': laciSell,
      });
    }
  }

  void _resetCSM() {
    laciCost = 0;
    laciSell = 0;
    laciMargin = 0;
    _potMenunggu = false;
    _potPersenTeks = '';
    ekspresi = 'COST / SELL / MARGIN direset';
  }

  void _gantiRound() {
    modeRound = modeRound == '5/4'
        ? 'CUT'
        : modeRound == 'CUT'
            ? 'F'
            : '5/4';
    ekspresi = 'ROUND = $modeRound';
    layar = formatHasil(_angkaLayar());
  }

  void _gantiAdd2() {
    modeAdd2 = !modeAdd2;
    ekspresi = modeAdd2 ? 'ADD2 ON: ketik 123 -> 1.23' : 'ADD2 OFF';
  }

  double _terapkanAdd2(double v) => modeAdd2 ? v / 100 : v;

  double get totalCek {
    double t = 0;
    for (final s in steps) {
      t += (s['jumlah'] as num?)?.toDouble() ?? 0;
    }
    return t;
  }

  // ===== BACKUP / RESTORE .BSKR (tombol BACKUP ganti AC, RESTORE ganti OFF) =====
  // Backup: ekspor semua data -> file .bskr -> lembar bagikan (WA / Drive / Files).
  // Restore: pilih file .bskr -> konfirmasi -> ganti semua data -> muat ulang.
  // _muatDariDB() di akhir sudah me-refresh UI + widget homescreen.
  Future<void> _backupBskr() async {
    if (_backupRestoreBerjalan) return;
    _backupRestoreBerjalan = true;
    _timerSimpanDB?.cancel();
    try {
      final ringkasan = await BackupBskr.eksporDanBagikan(_db);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Backup tersimpan: $ringkasan')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Backup gagal: $e')),
      );
    } finally {
      _backupRestoreBerjalan = false;
    }
  }

  Future<void> _restoreBskr() async {
    if (_backupRestoreBerjalan) return;
    _backupRestoreBerjalan = true;
    _timerSimpanDB?.cancel();
    try {
      final data = await BackupBskr.pilihFileBskr();
      if (data == null || !mounted) return;
      final yakin = await showDialog<bool>(
        context: context, // ignore: use_build_context_synchronously
        builder: (_) => AlertDialog(
          title: const Text('Restore backup?'),
          content: Text(
              'File ini berisi ${BackupBskr.ringkasan(data)}.\n\n'
              'Restore akan MENGGANTI semua data yang ada sekarang dengan isi file backup. Lanjutkan?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Ya, Restore'),
            ),
          ],
        ),
      );
      if (yakin != true || !mounted) return;
      await BackupBskr.terapkanRestore(_db, data);
      await _muatDariDB();
      if (!mounted) return;
      setState(() {
        layar = '0';
        ekspresi = '';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Restore berhasil: ${BackupBskr.ringkasan(data)}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Restore gagal: $e')),
      );
    } finally {
      // Auto-save hidup lagi hanya sesudah restore + muat ulang selesai,
      // jadi daftar di memori sudah sama dengan isi backup.
      _backupRestoreBerjalan = false;
    }
  }

  // ================= MODE STEP KALKULATOR (2026-12-09) =================
  // Alur: tap [+] di kartu baris PO -> panel PO ditutup, keypad tampil.
  // Ketik operasi lalu angka, boleh berkali-kali:
  //   x 6   + 5000   POT 10   (POT ada di strip tombol biru atas)
  // Layar menunjukkan hasil sementara baris itu. M+ (atau =) = semua step
  // baru masuk ke baris, dihitung ulang, lalu balik ke panel PO.
  // ON/C atau AC = batal, baris tidak berubah. ⌫ = hapus angka/step terakhir.
  void _mulaiModeStep(int i) {
    // FIX 2026-12-10: Harga / A yang baru diketik di baris ini ikut
    // dipakai dulu (pecahBaru), baru step ditambah di atasnya.
    _commitSemuaBarisPO(pecahBaru: {i});
    final baris = _bacaBarisPO();
    if (i < 0 || i >= baris.length) return;
    setState(() {
      _stepModeBaris = i;
      _stepModeAwal = (baris[i]['jumlah'] as num?)?.toDouble() ?? 0;
      _stepModeBaru.clear();
      _stepModeOps = '';
      _stepModeAngka = '';
      _poBarisDiedit = -1;
      _tombolKuningAktif = ''; // tutup panel kuning
      // FIX 2026-12-10: layar PO - Daftar Item tampil selama poTerbuka
      // = true, dan di sana keypad disembunyikan. Jadi poTerbuka harus
      // false supaya layar kalkulator + keypad + strip POT kelihatan.
      // _keluarModeStep() mengembalikan poTerbuka = true.
      poTerbuka = false;
      _resetKeyboard();
      _tampilModeStep();
    });
  }

  // Step yang sudah lengkap + step yang sedang diketik (kalau angkanya ada).
  List<Map<String, dynamic>> _stepModeSemua() {
    final semua = List<Map<String, dynamic>>.from(_stepModeBaru);
    final a = double.tryParse(_stepModeAngka);
    if (_stepModeOps.isNotEmpty && a != null) {
      semua.add({'ops': _stepModeOps, 'angka': a, 'user': true});
    }
    return semua;
  }

  void _tampilModeStep() {
    final semua = _stepModeSemua();
    layar = formatHasil(_hitungChain(_stepModeAwal, 1, semua));
    var teks = 'Step baris ${_stepModeBaris + 1}: ${formatHasil(_stepModeAwal)}';
    for (final pr in _stepModeBaru) {
      final ops = pr['ops'];
      final angka = formatHasil((pr['angka'] as num).toDouble());
      teks += ops == 'POT' ? ' POT $angka%' : ' $ops $angka';
    }
    if (_stepModeOps.isNotEmpty) {
      teks += ' $_stepModeOps $_stepModeAngka';
      if (_stepModeOps == 'POT') teks += '%';
    }
    ekspresi = _stepModeOps.isEmpty && _stepModeBaru.isEmpty
        ? '$teks • pilih x ÷ + - POT'
        : '$teks • akhiri M+';
    entryBaru = true;
  }

  void _keluarModeStep() {
    _stepModeBaris = -1;
    _stepModeBaru.clear();
    _stepModeOps = '';
    _stepModeAngka = '';
    _tombolKuningAktif = 'PO'; // balik lagi ke panel PO
    poTerbuka = true;
    layar = '0';
    ekspresi = '';
    entryBaru = true;
  }

  void _pencetModeStep(String t) {
    const opsKeypad = ['x', '÷', '+', '-', 'POT'];
    var pesan = '';
    var perluCommit = false;
    setState(() {
      if (opsKeypad.contains(t)) {
        final a = double.tryParse(_stepModeAngka);
        if (_stepModeOps.isNotEmpty && a != null) {
          _stepModeBaru.add({'ops': _stepModeOps, 'angka': a, 'user': true});
        }
        _stepModeOps = t;
        _stepModeAngka = '';
      } else if (('0123456789'.contains(t) && t.length == 1) ||
          t == '00' ||
          t == '.') {
        if (_stepModeOps.isEmpty) {
          pesan = 'Pilih operasi dulu: x ÷ + - atau POT';
        } else if (!(t == '.' && _stepModeAngka.contains('.'))) {
          _stepModeAngka += (t == '.' && _stepModeAngka.isEmpty) ? '0.' : t;
        }
      } else if (t == '⌫' || t == '▶') {
        if (_stepModeAngka.isNotEmpty) {
          _stepModeAngka =
              _stepModeAngka.substring(0, _stepModeAngka.length - 1);
        } else if (_stepModeOps.isNotEmpty) {
          _stepModeOps = '';
        } else if (_stepModeBaru.isNotEmpty) {
          _stepModeBaru.removeLast();
        }
      } else if (t == 'ON/C' || t == 'AC') {
        _keluarModeStep();
        pesan = 'Tambah step dibatalkan, baris tidak berubah.';
        return;
      } else if (t == 'M+' || t == '=') {
        final semua = _stepModeSemua();
        final i = _stepModeBaris;
        if (semua.isNotEmpty) {
          final chain = _poChain.putIfAbsent(i, () => <Map<String, dynamic>>[]);
          for (final pr in semua) {
            final j = chain.length;
            chain.add(pr);
            _chainCtrls['po-$i-chain-$j']?.dispose();
            _chainCtrls['po-$i-chain-$j'] =
                TextEditingController(text: '${pr['angka']}');
          }
          pesan = '${semua.length} step ditambahkan ke baris ${i + 1}.';
        }
        _keluarModeStep();
        perluCommit = semua.isNotEmpty;
        return;
      } else {
        pesan = 'Mode tambah step: pakai x ÷ + - POT, angka, ⌫, '
            'M+ selesai, ON/C batal.';
      }
      _tampilModeStep();
    });
    if (perluCommit) {
      // Hitung ulang + simpan baris, sama seperti M+ revisi baris.
      _commitSemuaBarisPO();
      _habisMPlus = true;
      _poPernahMPlus = true;
      setState(() {});
    }
    if (pesan.isNotEmpty && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(pesan)));
    }
  }

  void pencet(String t) {
    if (_mrIndex >= 0 && t != 'MR' && t != 'M-' && t != 'MC' && t != 'MRT') {
      _mrIndex = -1;
    }
    // FIX MR/MRT (chat ini): tombol lain = keluar dari mode info MRT.
    if (t != 'MRT') _mrtInfoAktif = false;
    HapticFeedback.lightImpact();
    // MODE STEP KALKULATOR: selama mode aktif, semua tombol keypad
    // ditangani _pencetModeStep (tidak mengganggu hitungan biasa).
    if (_stepModeBaris >= 0) {
      _pencetModeStep(t);
      return;
    }
    // BACKUP / RESTORE: bukan tombol kalkulator lagi (AC dan OFF sekarang
    // sudah balik jadi tombol sendiri), jadi ditangani di sini sebelum
    // setState kalkulator berjalan.
    if (t == 'BACKUP') {
      _backupBskr();
      return;
    }
    if (t == 'RESTORE') {
      _restoreBskr();
      return;
    }
    // FIX OFF (chat ini): tombol 📴 = tutup aplikasi saja.
    // Sama seperti OFF di kalkulator umum. Tidak menghapus PO, step,
    // memori, atau data apa pun — PO yang sudah tersimpan sudah aman di DB.
    if (t == '📴') {
      // V20: OFF = tutup aplikasi + widget kembali ke default
      // (Hari ini + semua customer). Reset dulu, baru tutup.
      PoHomescreenSync.resetFilterWidget().whenComplete(() {
        SystemNavigator.pop();
      });
      return;
    }
    setState(() {
      if (_potMenunggu && t != 'POT' && !(t.length == 1 && '0123456789.'.contains(t))) { _potMenunggu = false; _potPersenTeks = ''; } // keluar mode POT, hasil diskon tetap di layar
      if (t == 'ON/C') {
        layar = '0';
        entryBaru = true;
        adaError = false;
        _hargaLayarDiubah = false;
      } else if (t == 'AC') {
        // FIX AC (chat ini): ALL CLEAR = bersihkan semua state hitungan
        // kalkulator: angka di layar, ekspresi, operasi tertunda, hasil
        // sementara (akumulator), ulangan '=' (lastOp/lastAngka2), error,
        // POT yang lagi menunggu, memori kalkulator, dan info MR/MRT
        // yang lagi tampil di layar.
        // TIDAK disentuh: baris PO yang terbuka, step CEK, PO tersimpan,
        // nama pelanggan, WA, alamat, daftar barang (LS).
        // Bedanya dengan MC: MC menghapus memori + baris PO + step CEK.
        // Bedanya dengan ON/C: ON/C hanya buang angka yang lagi diketik.
        layar = '0';
        ekspresi = '';
        akumulator = 0;
        lastOp = '';
        opPending = '';
        lastAngka2 = 0;
        entryBaru = true;
        adaError = false;
        _hargaLayarDiubah = false;
        memori = 0;
        _potMenunggu = false;
        _potModePlusMinus = false;
        _potOp = '';
        _potFinal = false;
        _mrIndex = -1;
        _mrDariPo = false;
        _mrtTerbuka = false;
        _mrtInfoAktif = false;
        Future.microtask(() {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                    'AC: hitungan dibersihkan. Baris PO + step CEK tetap.')),
            );
          }
        });
      } else if (t == 'PO') {
        _onTapTombolKuning('PO');
      } else if (t == 'LS') {
        _onTapTombolKuning('LS');
      } else if (t == 'CEK') {
        _onTapTombolKuning('CEK');
      } else if (t == 'CPS') {
        _onTapTombolKuning('CPS');
      } else if (t == 'RIW') {
        _onTapTombolKuning('RIW');
      } else if (t == 'TAX+') {
        _pencetTaxPlus();
      } else if (t == 'TAX-') {
        _pencetTaxMin();
      } else if (t == 'SET TAX') {
        _setTax();
      } else if (t == 'COST') {
        _pencetCost();
      } else if (t == 'SELL') {
        _pencetSell();
      } else if (t == 'MARGIN') {
        _pencetMargin();
      } else if (t == 'POT') {
        _pencetPot();
      } else if (t == 'CSM CLR') {
        _resetCSM();
      } else if (t == 'ROUND') {
        _gantiRound();
      } else if (t == 'ADD2') {
        _gantiAdd2();
      } else if (t == 'BEP') {
        if (hargaAcuan > 0) {
          layar = formatHasil(hargaAcuan * 1.1);
          ekspresi = 'BEP = Acuan x 110%';
        } else {
          layar = formatHasil((double.tryParse(_stripBacktick(layar)) ?? 0) + 120);
        }
        entryBaru = true;
      } else if (t == 'M+') {
        // V13 (KLARIFIKASI): M+ KEYPAD mengakhiri edit 1 baris PO.
        // Alur: dari edit PO -> kembali ke aplikasi utama (keypad) ->
        // tap field baris -> + hijau nambah step chain (x, ÷, +, -, POT)
        // -> tekan M+ keypad -> baris itu kehitung ulang + tersimpan,
        // balik lagi ke edit PO. TIDAK buka LS, TIDAK nambah baris baru.
        // Cabang ini jalan kalau ada baris PO yang sedang diedit
        // (field-nya terakhir di-tap). Kalau tidak ada, M+ jalan
        // seperti biasa: tambah barang dari LS ke PO.
        if (_poBarisDiedit >= 0 &&
            _poBarisDiedit < ref.read(poProvider).items.length) {
          _commitSemuaBarisPO(); // Baca ulang controller, hitung ulang.
          final idxRevisi = _poBarisDiedit;
          _poBarisDiedit = -1;
          _habisMPlus = true; // = berikutnya menutup PO ini.
          _poPernahMPlus = true;
          // V19: state hitung lama dibersihkan supaya = sesudah M+ tidak
          // mengulang lastOp basi (misal M+ lalu kepencet angka lalu =).
          lastOp = '';
          lastAngka2 = 0;
          opPending = '';
          op = '';
          akumulator = 0;
          _tombolKuningAktif = 'PO'; // Balik lagi ke edit PO.
          poTerbuka = true;
          layar = '0';
          entryBaru = true;
          Future.microtask(() {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Baris ${idxRevisi + 1} direvisi.')),
              );
            }
          });
          return;
        }
        // FIX REVIEW V26 (2.2): qty tidak lagi ditebak dari harga.
        // Dulu: ketik 5000 pada barang harga 5000 -> dianggap qty 1
        // karena angkanya sama dengan harga. Sekarang: angka yang
        // diketik = qty, apa adanya. Tap LS tanpa ketik apa-apa tetap
        // qty 1 lewat cabang terakhir (bukan lewat tebakan harga).
        int qtyPO;
        if (!entryBaru) {
          final angkaKetik = int.tryParse(_stripBacktick(layar)) ?? 1;
          qtyPO = angkaKetik;
        } else if (_qtyMPlus != null) {
          qtyPO = _qtyMPlus!.round();
        } else if (adaQtyHitung) {
          qtyPO = qtyHitung.round();
        } else {
          qtyPO = 1;
        }
        final qtyAman = qtyPO <= 0 ? 1 : qtyPO;
        memori += double.tryParse(_stripBacktick(layar)) ?? 0;
        if (barangDipilih != null) {
          final hargaAwal = int.tryParse("${barangDipilih!["harga1"]}") ?? 0;
          final nilaiLayar = double.tryParse(_stripBacktick(layar)) ?? 0;
          int harga = hargaAwal;
          if (_hargaLayarDiubah) {
            if (opPending.isNotEmpty && akumulator > 0) {
              harga = akumulator.round();
            } else if (nilaiLayar > 0 && lastOp.isEmpty) {
              // FIX REVIEW V26 (2.1): layar baru boleh dipakai sebagai
              // harga kalau ia angka yang diketik user, BUKAN hasil
              // '='. Dulu: ketik 3 lalu M+ pada barang 20000 -> harga
              // diambil dari layar (3) -> total 3 x 3 = 9. Dulu juga:
              // 3 x 20000 = lalu M+ -> harga = subtotal 60000 ->
              // total 3 x 60000 = 180000. Sekarang kalau layar adalah
              // hasil '=' (lastOp terisi), pakai harga barang (hargaAwal).
              harga = nilaiLayar.round();
            }
          }
          final satuanBarang = "${barangDipilih!["satuan"] ?? ''}".trim();
          final jumlah = qtyAman * harga;
          final opLS = (barangDipilih!["opPecah"]?.toString() ?? 'x');
          final isiLS = double.tryParse("${barangDipilih!["isiSatuan"]}") ?? 0;
          final hargaVarianLS =
              double.tryParse("${barangDipilih!["hargaVarian"]}") ?? 0;
          final idxPoBaru = ref.read(poProvider).items.length;
          // Nama baris PO: NamaBarang=>varian (kalau ada varian yang di-tap).
          final varianTap = "${barangDipilih!["varian"] ?? ''}".trim();
          final namaPo = varianTap.isEmpty
              ? "${barangDipilih!["nama"]}"
              : "${barangDipilih!["nama"]}=>$varianTap";
          final it = parseInputCepat("$qtyAman x $namaPo $harga");
          if (it != null) {
            ref.read(poProvider.notifier).tambahItem(
                it.copyWith(satuan: satuanBarang.isEmpty ? 'pcs' : satuanBarang));
          }
          final idxStepBaru = steps.length;
          steps.add({
            'item':
                "$namaPo : $qtyAman x ${formatRupiah(harga)} = ${formatRupiah(jumlah)}",
            'rumus':
                "$namaPo : $qtyAman x ${formatRupiah(harga)} = ${formatRupiah(jumlah)}",
            'harga': harga,
            'qty': qtyAman,
            'jumlah': jumlah,
            'satuan': satuanBarang,
            'chain': <Map<String, dynamic>>[],
            'opPecah': opLS,
          });
          if (hargaVarianLS > 0 && isiLS > 0) {
            _acuanDariLS['step-$idxStepBaru'] = {
              'hargaSatuan': hargaVarianLS,
              'angkaSatuan': isiLS,
              'op': opLS,
            };
            _acuanDariLS['po-$idxPoBaru'] = {
              'hargaSatuan': hargaVarianLS,
              'angkaSatuan': isiLS,
              'op': opLS,
            };
            _opPecah['step-$idxStepBaru-op'] = opLS;
            _opPecah['po-$idxPoBaru-op'] = opLS;
          }
          _poCtrls['$idxPoBaru-harga']?.text = '$harga';
          _poCtrls['$idxPoBaru-satuan']?.text = satuanBarang;
          _stepCtrls['$idxStepBaru-harga']?.text = '$harga';
          _stepCtrls['$idxStepBaru-satuan']?.text = satuanBarang;
        }
        _hargaLayarDiubah = false;
        _habisMPlus = true;
        _poPernahMPlus = true;
        // V19: state hitung lama dibersihkan (lihat M+ revisi di atas).
        lastOp = '';
        lastAngka2 = 0;
        opPending = '';
        op = '';
        akumulator = 0;
        layar = '0';
        entryBaru = true;
        adaQtyHitung = false;
      } else if (t == 'M-') {
        if (_mrIndex >= 0 && _mrJumlahBaris() > 0) {
          final idx = _mrIndex.clamp(0, _mrJumlahBaris() - 1);
          final hapus = _mrBaris(idx);
          memori -= hapus['jumlah'] as double;
          if (steps.isNotEmpty && idx < steps.length) {
            steps.removeAt(idx);
            _geserStateBarisSetelahHapus('step', idx);
            _bangunStepCtrls();
          }
          final poItemsM = ref.read(poProvider).items;
          if (idx < poItemsM.length) {
            ref.read(poProvider.notifier).hapusItem(idx);
            _geserStateBarisSetelahHapus('po', idx);
            _disposeMapCtrls(_poCtrls);
          }
          if (_mrJumlahBaris() == 0) {
            _mrIndex = -1;
            layar = '0';
            ekspresi = 'MR: semua baris sudah dihapus.';
            entryBaru = true;
          } else {
            if (_mrIndex >= _mrJumlahBaris()) _mrIndex = _mrJumlahBaris() - 1;
            final st = _mrBaris(_mrIndex);
            layar = formatHasil(st['jumlah'] as double);
            ekspresi = "MR ${_mrIndex + 1}/${_mrJumlahBaris()} • ${st['teks']}";
            entryBaru = true;
          }
          Future.microtask(() {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Baris MR dihapus.')));
            }
          });
        } else {
          memori -= double.tryParse(_stripBacktick(layar)) ?? 0;
          var pesanM = '';
          final poItemsM = ref.read(poProvider).items;
          // FIX REVIEW V26 (2.8): M- dulu menghapus baris PO terakhir
          // DAN step terakhir walau keduanya tidak berpasangan (step
          // dari '=' tidak pernah sampai ke PO, tapi PO-nya tetap
          // ikut terhapus). Sekarang: baris PO hanya ikut terhapus
          // kalau namanya muncul di step terakhir (pasangan M+ yang
          // sama). Kalau tidak, step saja yang dihapus dan baris PO
          // dipertahankan.
          var poIkutTerhapus = false;
          if (poItemsM.isNotEmpty && steps.isNotEmpty) {
            final lastIdx = poItemsM.length - 1;
            final namaHapus = poItemsM.last.namaBarang;
            final teksStepTerakhir =
                '${steps.last['item'] ?? steps.last['rumus'] ?? ''}';
            if (namaHapus.isNotEmpty &&
                teksStepTerakhir.contains(namaHapus)) {
              ref.read(poProvider.notifier).hapusItem(lastIdx);
              _geserStateBarisSetelahHapus('po', lastIdx);
              _disposeMapCtrls(_poCtrls);
              pesanM = 'Baris PO "$namaHapus" dihapus. ';
              poIkutTerhapus = true;
            }
          } else if (poItemsM.isNotEmpty && steps.isEmpty) {
            final lastIdx = poItemsM.length - 1;
            final namaHapus = poItemsM.last.namaBarang;
            ref.read(poProvider.notifier).hapusItem(lastIdx);
            _geserStateBarisSetelahHapus('po', lastIdx);
            _disposeMapCtrls(_poCtrls);
            pesanM = 'Baris PO "$namaHapus" dihapus. ';
            poIkutTerhapus = true;
          }
          if (steps.isNotEmpty) {
            final lastIdxStep = steps.length - 1;
            steps.removeLast();
            _geserStateBarisSetelahHapus('step', lastIdxStep);
            _bangunStepCtrls();
            pesanM += 'Step terakhir CEK dihapus.';
            if (!poIkutTerhapus && poItemsM.isNotEmpty) {
              pesanM += ' Baris PO dipertahankan (bukan pasangannya).';
            }
          }
          if (pesanM.isEmpty) pesanM = 'Tidak ada baris PO / step CEK.';
          layar = '0';
          entryBaru = true;
          final pesanFinal = pesanM;
          Future.microtask(() {
            if (mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text(pesanFinal)));
            }
          });
        }
      } else if (t == 'MRT') {
        // FIX MR/MRT (chat ini): tap MRT = grand total PO + info PO.
        // Layar: atas = No. PO • pembeli, tengah = grand total,
        // bawah = WA • alamat (lihat _teksBarisTapLayar).
        // Tanpa label atas/tengah/bawah. Tap lagi = tutup info MRT.
        _mrtTerbuka = !_mrtTerbuka;
        _mrtInfoAktif = _mrtTerbuka;
        if (_mrtTerbuka) {
          _mrIndex = -1;
          _mrDariPo = false;
          layar = formatHasil(_totalGrandPo());
          final namaMrt = _pelangganC.text.trim().isEmpty
              ? 'Tanpa Nama'
              : _pelangganC.text.trim();
          ekspresi = '${_nomorPO()} • $namaMrt';
        } else {
          layar = '0';
          ekspresi = '';
        }
        entryBaru = true;
      } else if (t == 'MR') {
        // FIX MR/MRT (chat ini): tap MR jalan per baris. Kalau MR
        // datang dari tap kartu PO (_mrDariPo) jalannya di baris PO,
        // kalau tidak jalur lama (step / baris PO).
        // Layar: atas = nama • posisi, tengah = total sebaris,
        // bawah = qty satuan × harga (lihat _teksBarisTapLayar).
        // Tanpa label atas/tengah/bawah.
        var nMR = _mrJumlahBarisAktif();
        if (nMR == 0 && _mrDariPo) {
          _mrDariPo = false;
          nMR = _mrJumlahBaris();
        }
        if (nMR == 0) {
          _mrIndex = -1;
          layar = '0';
          ekspresi = 'MR: tidak ada baris M+.';
          entryBaru = true;
        } else {
          _mrtInfoAktif = false;
          if (_mrIndex < 0) {
            _mrIndex = 0;
          } else {
            _mrIndex = (_mrIndex + 1) % nMR;
          }
          final bMR = _mrBarisAktif();
          layar = formatHasil((bMR['jumlah'] as num).toDouble());
          ekspresi = "${bMR['nama']} • ${_mrIndex + 1}/$nMR";
          entryBaru = true;
        }
      } else if (t == 'MC') {
        final nPO = ref.read(poProvider).items.length;
        final nStep = steps.length;
        memori = 0;
        _mrIndex = -1;
        _mrtTerbuka = false;
        // FIX MR/MRT (chat ini): MC = MR balik ke baris 1 + info MRT tutup.
        _mrtInfoAktif = false;
        _mrDariPo = false;
        _tulisUlangPO([]);
        steps.clear();
        _stepTerpilih.clear();
            _bersihkanSemuaStatePecah('step');
        _disposeMapCtrls(_stepCtrls);
        layar = '0';
        entryBaru = true;
        final pesanFinal =
            'MC: semua M+ dibersihkan ($nPO baris PO + $nStep step CEK).';
        Future.microtask(() {
          if (mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(pesanFinal)));
          }
        });
      } else if (t == 'MU') {
        final modal = double.tryParse(_stripBacktick(layar)) ?? 0;
        final jual = modal / (1 - 0.10);
        ekspresi = 'MU 10% dari ${formatHasil(modal)}';
        layar = formatHasil(jual);
        entryBaru = true;
      } else if (t == '▶' || t == '⌫') {
        if (adaError) {
          layar = '0';
          adaError = false;
          entryBaru = true;
        } else if (!entryBaru) {
          _hargaLayarDiubah = true;
          if (layar.length > 1) {
            layar = _groupBacktick(_stripBacktick(layar)
                .substring(0, _stripBacktick(layar).length - 1));
            if (layar.isEmpty || layar == '-') layar = '0';
          } else {
            layar = '0';
          }
        }
      } else if (['+', '-', 'x', '÷', '/'].contains(t)) {
        _inputOperator(t);
      } else if (t == '=') {
        if (modeAdd2 && opPending.isEmpty) {
          layar = formatHasil(_terapkanAdd2(_angkaLayar()));
        }
        _inputSamaDengan();
      } else if (t == '+/-') {
        if (adaError) return;
        _hargaLayarDiubah = true;
        if (layar.startsWith('-')) {
          layar = layar.substring(1);
        } else if (layar != '0') {
          layar = '-$layar';
        }
      } else if (t == '%') {
        _inputPersen();
      } else {
        if (_potMenunggu) {
          _inputAngkaPot(t);
        } else {
          _inputAngka(t);
        }
      }
    });
  }

  void bukaFormTambahBarang({Map<String, dynamic>? barangEdit, bool kilat = false}) {
    _diFormTambahBarang = true;
    final edit = barangEdit != null;
    final kodeLama = edit ? '${barangEdit["kode"] ?? ''}' : '';
    if (edit) {
      final b = barangEdit;
      kodeCtrl.text = '${b["kode"] ?? ''}';
      namaCtrl.text = '${b["nama"] ?? ''}';
      final kat = '${b["kategori"] ?? ''}';
      if (kat.isNotEmpty && !listKategori.contains(kat)) {
        listKategori.add(kat);
      }
      kategoriPilih = kat.isNotEmpty ? kat : listKategori.first;
      unitCtrl.text = '${b["satuan"] ?? ''}';
      kategoriBaruCtrl.clear();
      final hargaListLama =
          (b["hargaList"] as List?)?.map((e) => '$e').toList();
      final satuanPerVarianLama = (b["satuanPerVarian"] as List?)
          ?.map((g) => (g as List).map((x) {
                final m = Map<String, dynamic>.from(x as Map);
                return SatuanItem(
                  satuan: '${m["satuan"] ?? ''}',
                  dasar: m["dasar"] == true,
                  qty: '${m["qty"] ?? ''}',
                  isi: '${m["isi"] ?? ''}',
                  op: '${m["op"] ?? 'x'}',
                  nominal: '${m["nominal"] ?? ''}',
                  satuanBaru: '${m["satuanBaru"] ?? ''}',
                );
              }).toList())
          .toList();
      final varianTeks = '${b["varian"] ?? ''}';
      final varianList = varianTeks
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      final nVarian = varianList.isEmpty ? 1 : varianList.length;
      varianCtrls.clear();
      hargaCtrls.clear();
      satuanPerVarian = [];
      for (var gi = 0; gi < nVarian; gi++) {
        varianCtrls.add(TextEditingController(
            text: gi < varianList.length ? varianList[gi] : ''));
        final hargaGi = (hargaListLama != null && gi < hargaListLama.length)
            ? hargaListLama[gi]
            : (gi == 0 ? '${b["harga1"] ?? ''}' : '');
        hargaCtrls.add(TextEditingController(text: hargaGi));
        if (satuanPerVarianLama != null &&
            gi < satuanPerVarianLama.length &&
            satuanPerVarianLama[gi].isNotEmpty) {
          satuanPerVarian.add(satuanPerVarianLama[gi]);
        } else if (gi == 0) {
          final sl = (b["satuanList"] as List?) ?? [];
          satuanPerVarian.add(sl.isNotEmpty
              ? sl.map((x) {
                  final m = Map<String, dynamic>.from(x as Map);
                  return SatuanItem(
                    satuan: '${m["satuan"] ?? ''}',
                    dasar: m["dasar"] == true,
                    qty: '${m["qty"] ?? ''}',
                    isi: '${m["isi"] ?? ''}',
                    op: '${m["op"] ?? 'x'}',
                    nominal: '${m["nominal"] ?? ''}',
                    satuanBaru: '${m["satuanBaru"] ?? ''}',
                  );
                }).toList()
              : _satuanBaruKosong());
        } else {
          satuanPerVarian.add(_satuanBaruKosong());
        }
      }
      harga1Ctrl.text = hargaCtrls.first.text;
      satuanList = _satuanGabunganMap()
          .map((m) => SatuanItem(
                satuan: '${m["satuan"] ?? ''}',
                dasar: m["dasar"] == true,
                qty: '${m["qty"] ?? ''}',
                isi: '${m["isi"] ?? ''}',
                op: '${m["op"] ?? 'x'}',
                nominal: '${m["nominal"] ?? ''}',
                satuanBaru: '${m["satuanBaru"] ?? ''}',
              ))
          .toList();
    } else {
      kodeCtrl.clear();
      namaCtrl.clear();
      kategoriPilih = listKategori.first;
      unitCtrl.clear();
      harga1Ctrl.clear();
      kategoriBaruCtrl.clear();
      varianCtrls.clear();
      varianCtrls.add(TextEditingController());
      hargaCtrls.clear();
      hargaCtrls.add(TextEditingController());
      satuanPerVarian = [_satuanBaruKosong()];
      satuanList = [
        SatuanItem(
            satuan: '',
            dasar: true,
            qty: '',
            isi: '',
            op: 'x',
            nominal: '',
            satuanBaru: '')
      ];
    }
    // LS KILAT: draft teks diurai ke state form yang SAMA (kodeCtrl,
    // namaCtrl, kategoriPilih, unitCtrl, varianCtrls, hargaCtrls,
    // satuanPerVarian). Tidak ada kode/kategori otomatis diam-diam dan
    // tidak ada jalur simpan kedua: tombol Simpan Barang di bawah sheet
    // ini yang dipakai kedua jalur.
    final draftCtrl =
        TextEditingController(text: kilat ? queryLS.trim() : '');
    String? editKilat; // 'nama' | 'v<gi>' | 's<gi>-<ui>'
    final eCtrls = <String, TextEditingController>{};
    TextEditingController eCtrl(String k, String awal) {
      final c = eCtrls.putIfAbsent(k, () => TextEditingController());
      c.text = awal;
      return c;
    }

    void terapkanDraft(String teks) {
      final d = parseDraftKilat(teks);
      namaCtrl.text = d.nama;
      varianCtrls.clear();
      hargaCtrls.clear();
      satuanPerVarian = [];
      if (d.varian.isEmpty) {
        varianCtrls.add(TextEditingController());
        hargaCtrls.add(TextEditingController());
        satuanPerVarian = [_satuanBaruKosong()];
        return;
      }
      for (final v in d.varian) {
        varianCtrls.add(TextEditingController(text: v.nama));
        final hargaTeks = v.harga == v.harga.roundToDouble()
            ? '${v.harga.round()}'
            : '${v.harga}';
        hargaCtrls.add(TextEditingController(text: hargaTeks));
        final dasar = SatuanItem(
            satuan: v.satuanDasar,
            dasar: true,
            qty: '1',
            isi: '1',
            op: 'x',
            nominal: '',
            satuanBaru: '');
        refreshNominal(dasar, hargaTeks: hargaTeks);
        final grup = <SatuanItem>[dasar];
        for (final st in v.satuan) {
          final item = SatuanItem(
              satuan: st.nama,
              dasar: false,
              qty: '1',
              isi: st.isi == st.isi.roundToDouble()
                  ? '${st.isi.round()}'
                  : '${st.isi}',
              op: st.op,
              nominal: '',
              satuanBaru: st.unit);
          if (st.nominalManual != null) {
            // Nominal manual tidak ditimpa rumus, sama seperti form lama.
            item.nominalManual = true;
            item.nominalCtrl.text = '${st.nominalManual!.round()}';
          } else {
            refreshNominal(item, hargaTeks: hargaTeks);
          }
          grup.add(item);
        }
        satuanPerVarian.add(grup);
      }
      unitCtrl.text = d.varian.first.satuanDasar;
      harga1Ctrl.text = hargaCtrls.first.text;
    }

    if (kilat && draftCtrl.text.isNotEmpty) terapkanDraft(draftCtrl.text);
    _satuanCtrlDialog = null;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) {
        return StatefulBuilder(builder: (ctx2, setSheet) {
          // LS KILAT: kartu draft + hasil uraian di atas form lama.
          // Tap nama/varian/satuan membuka input field di atas baris itu;
          // editnya sinkron balik ke draft dan ke state form yang sama.
          Widget editorKilat(DraftKilat d) {
            void terapkanEdit() {
              final dd = parseDraftKilat(draftCtrl.text);
              if (editKilat == 'nama') {
                dd.nama = eCtrls['nama']!.text.trim();
              } else if (editKilat!.startsWith('v')) {
                final gi = int.parse(editKilat!.substring(1));
                if (gi < dd.varian.length) {
                  final v = dd.varian[gi];
                  v.nama = eCtrls['v-nama']!.text.trim();
                  v.harga = double.tryParse(eCtrls['v-harga']!
                          .text
                          .replaceAll(RegExp(r'[^0-9]'), '')) ??
                      0;
                  v.satuanDasar = eCtrls['v-dasar']!.text.trim().isEmpty
                      ? 'pcs'
                      : eCtrls['v-dasar']!.text.trim();
                }
              } else if (editKilat!.startsWith('s')) {
                final bagian = editKilat!.substring(1).split('-');
                final gi = int.parse(bagian[0]);
                final ui = int.parse(bagian[1]);
                if (gi < dd.varian.length &&
                    ui < dd.varian[gi].satuan.length) {
                  final st = dd.varian[gi].satuan[ui];
                  st.nama = eCtrls['s-nama']!.text.trim();
                  st.isi = double.tryParse(
                          eCtrls['s-isi']!.text.replaceAll(',', '.')) ??
                      1;
                  st.op = eCtrls['s-op']!.text == '÷' ? '÷' : 'x';
                  st.unit = eCtrls['s-unit']!.text.trim();
                  final manualTeks = eCtrls['s-nominal']!
                      .text
                      .replaceAll(RegExp(r'[^0-9]'), '');
                  st.nominalManual =
                      manualTeks.isEmpty ? null : double.parse(manualTeks);
                }
              }
              draftCtrl.text = draftKilatKeTeks(dd);
              terapkanDraft(draftCtrl.text);
              editKilat = null;
            }

            final tombolTerapkan = SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.amber.shade700),
                onPressed: () => setSheet(terapkanEdit),
                child: const Text('Terapkan ke Draft'),
              ),
            );
            Widget kotak(List<Widget> isi) => Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade50,
                    border: Border.all(color: Colors.amber.shade300),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: isi),
                );
            if (editKilat == 'nama') {
              return kotak([
                const Text('Nama Barang',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                TextField(
                    controller: eCtrls['nama'],
                    decoration: dec('Nama barang'),
                    onChanged: (_) => setSheet(() {})),
                _chipSaranForm(
                    _saranNamaBarang(eCtrls['nama']!.text)
                        .map((b) => '${b['nama']}')
                        .toList(),
                    eCtrls['nama']!,
                    setSheet),
                tombolTerapkan,
              ]);
            }
            if (editKilat != null && editKilat!.startsWith('v')) {
              return kotak([
                const Text('Varian',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                Row(children: [
                  Expanded(
                      child: TextField(
                          controller: eCtrls['v-nama'],
                          decoration: dec('Varian'),
                          onChanged: (_) => setSheet(() {}))),
                  const SizedBox(width: 6),
                  Expanded(
                      child: TextField(
                          controller: eCtrls['v-harga'],
                          keyboardType: TextInputType.number,
                          decoration: dec('Harga varian'))),
                  const SizedBox(width: 6),
                  SizedBox(
                      width: 76,
                      child: TextField(
                          controller: eCtrls['v-dasar'],
                          decoration: dec('Satuan dasar'),
                          onChanged: (_) => setSheet(() {}))),
                ]),
                _chipSaranForm(_saranVarian(eCtrls['v-nama']!.text),
                    eCtrls['v-nama']!, setSheet),
                _chipSaranForm(_saranSatuan(eCtrls['v-dasar']!.text),
                    eCtrls['v-dasar']!, setSheet),
                tombolTerapkan,
              ]);
            }
            // Editor satuan: nama + isi + ops x/÷ + unit + harga ops satuan.
            return kotak([
              const Text('Satuan — harga ops satuan',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              Wrap(spacing: 6, runSpacing: 6, children: [
                SizedBox(
                    width: 110,
                    child: TextField(
                        controller: eCtrls['s-nama'],
                        decoration: dec('Satuan'),
                        onChanged: (_) => setSheet(() {}))),
                SizedBox(
                    width: 70,
                    child: TextField(
                        controller: eCtrls['s-isi'],
                        keyboardType: TextInputType.number,
                        decoration: dec('Isi'))),
                SizedBox(
                  width: 44,
                  height: 44,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                        padding: EdgeInsets.zero,
                        shape: const CircleBorder()),
                    onPressed: () => setSheet(() {
                      eCtrls['s-op']!.text =
                          eCtrls['s-op']!.text == 'x' ? '÷' : 'x';
                    }),
                    child: Text(eCtrls['s-op']!.text,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold)),
                  ),
                ),
                SizedBox(
                    width: 90,
                    child: TextField(
                        controller: eCtrls['s-unit'],
                        decoration: dec('Unit'),
                        onChanged: (_) => setSheet(() {}))),
                SizedBox(
                    width: 150,
                    child: TextField(
                        controller: eCtrls['s-nominal'],
                        keyboardType: TextInputType.number,
                        decoration: dec('Harga ops satuan (kosong=otomatis)',
                            prefix: 'Rp '))),
              ]),
              _chipSaranForm(_saranSatuan(eCtrls['s-nama']!.text),
                  eCtrls['s-nama']!, setSheet),
              _chipSaranForm(_saranSatuan(eCtrls['s-unit']!.text),
                  eCtrls['s-unit']!, setSheet),
              tombolTerapkan,
            ]);
          }

          Widget seksiKilat() {
            final d = parseDraftKilat(draftCtrl.text);
            void tambahBaris(String baris) {
              final lama = draftCtrl.text.trimRight();
              draftCtrl.text = lama.isEmpty ? baris : '$lama\n$baris';
              terapkanDraft(draftCtrl.text);
            }

            return Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                border: Border.all(color: Colors.amber.shade400),
                borderRadius: BorderRadius.circular(12),
                color: const Color(0xFFFFF8E1),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Draft Kilat ⚡',
                      style: TextStyle(
                          fontSize: 15, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(
                        child: TextField(
                            controller: kodeCtrl, decoration: dec('Code *'))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: kategoriPilih,
                        decoration: dec('Kategori'),
                        items: listKategori
                            .map((e) => DropdownMenuItem(
                                value: e,
                                child: Text(e,
                                    style: const TextStyle(fontSize: 13))))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setSheet(() => kategoriPilih = v);
                        },
                      ),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  TextField(
                    controller: draftCtrl,
                    maxLines: 8,
                    minLines: 4,
                    style: const TextStyle(
                        fontFamily: 'monospace', fontSize: 13),
                    decoration: dec(
                        'Kanal C7570\n@Putih 12166 btg\n+ikat x10 btg\n+dus x50 btg = 580000'),
                    onChanged: (v) => setSheet(() => terapkanDraft(v)),
                  ),
                  Wrap(spacing: 6, children: [
                    ActionChip(
                      label: const Text('+ Varian'),
                      onPressed: () =>
                          setSheet(() => tambahBaris('@VarianBaru 10000 pcs')),
                    ),
                    ActionChip(
                      label: const Text('+ Satuan'),
                      onPressed: () => setSheet(() => tambahBaris(
                          '+dus x24 ${d.varian.isEmpty ? 'pcs' : d.varian.last.satuanDasar}')),
                    ),
                    ActionChip(
                      label: const Text('⧉ Salin varian terakhir'),
                      onPressed: () => setSheet(() {
                        if (d.varian.isEmpty) return;
                        final v = d.varian.last;
                        final salin = DraftVarianKilat(
                          nama: v.nama.isEmpty ? 'VarianBaru' : '${v.nama}2',
                          harga: v.harga,
                          satuanDasar: v.satuanDasar,
                          satuan: v.satuan
                              .map((st) => DraftSatuanKilat(
                                  nama: st.nama,
                                  op: st.op,
                                  isi: st.isi,
                                  unit: st.unit,
                                  nominalManual: st.nominalManual))
                              .toList(),
                        );
                        final dd = parseDraftKilat(draftCtrl.text)
                          ..varian.add(salin);
                        draftCtrl.text = draftKilatKeTeks(dd);
                        terapkanDraft(draftCtrl.text);
                      }),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  if (editKilat == 'nama') editorKilat(d),
                  InkWell(
                    onTap: () => setSheet(() {
                      editKilat = editKilat == 'nama' ? null : 'nama';
                      eCtrl('nama', d.nama);
                    }),
                    child: Text(
                      d.nama.isEmpty
                          ? 'Nama barang (tap untuk isi) ✏️'
                          : '${d.nama} ✏️',
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                  for (var gi = 0; gi < d.varian.length; gi++) ...[
                    if (editKilat == 'v$gi') editorKilat(d),
                    InkWell(
                      onTap: () => setSheet(() {
                        editKilat = editKilat == 'v$gi' ? null : 'v$gi';
                        eCtrl('v-nama', d.varian[gi].nama);
                        eCtrl('v-harga', '${d.varian[gi].harga.round()}');
                        eCtrl('v-dasar', d.varian[gi].satuanDasar);
                      }),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('${d.varian[gi].nama} ✏️',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Colors.teal)),
                              Text(
                                  '${formatRupiah(d.varian[gi].harga.round())} / ${d.varian[gi].satuanDasar}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Colors.green)),
                            ]),
                      ),
                    ),
                    for (var ui = 0;
                        ui < d.varian[gi].satuan.length;
                        ui++) ...[
                      if (editKilat == 's$gi-$ui') editorKilat(d),
                      InkWell(
                        onTap: () => setSheet(() {
                          editKilat =
                              editKilat == 's$gi-$ui' ? null : 's$gi-$ui';
                          final st = d.varian[gi].satuan[ui];
                          eCtrl('s-nama', st.nama);
                          eCtrl(
                              's-isi',
                              st.isi == st.isi.roundToDouble()
                                  ? '${st.isi.round()}'
                                  : '${st.isi}');
                          eCtrl('s-op', st.op);
                          eCtrl('s-unit', st.unit);
                          eCtrl(
                              's-nominal',
                              st.nominalManual == null
                                  ? ''
                                  : '${st.nominalManual!.round()}');
                        }),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 14, top: 3),
                          child: Row(
                              mainAxisAlignment:
                                  MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                    '↳ 1 ${d.varian[gi].satuan[ui].nama} = '
                                    '${d.varian[gi].satuan[ui].isi.round()} '
                                    '${d.varian[gi].satuan[ui].unit} • '
                                    '${d.varian[gi].satuan[ui].nominalManual != null ? 'manual' : 'otomatis'} ✏️',
                                    style: const TextStyle(fontSize: 12)),
                                Text(
                                    formatRupiah(double.tryParse(
                                                satuanPerVarian[gi][ui + 1]
                                                    .nominalCtrl
                                                    .text) ??
                                        0),
                                    style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold)),
                              ]),
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 6),
                ],
              ),
            );
          }

          return Padding(
            padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom,
                left: 12,
                right: 12,
                top: 12),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        edit ? 'Edit Barang' : 'Tambah Barang',
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(ctx)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (kilat) seksiKilat(),
                  // LS KILAT bersih: mode kilat hanya kartu + tombol
                  // Simpan. Form lama di bawah kartu disembunyikan
                  // (datanya tetap sama, draft mengisi state yang sama).
                  if (!kilat) ...[
                  Row(children: [
                    Expanded(
                        child: TextField(
                            controller: kodeCtrl, decoration: dec('Code *'))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: namaCtrl,
                        decoration: dec('Name *'),
                        onChanged: (_) => setSheet(() {}),
                      ),
                    ),
                  ]),
                  _chipSaranForm(
                      _saranNamaBarang(namaCtrl.text)
                          .map((b) => '${b['nama']}')
                          .toList(),
                      namaCtrl,
                      setSheet),
                  const SizedBox(height: 12),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Category • dropdown + tambah/delete',
                              style: TextStyle(fontSize: 11)),
                          const SizedBox(height: 4),
                          DropdownButtonFormField<String>(
                            initialValue: kategoriPilih,
                            decoration: dec('Kategori'),
                            items: listKategori
                                .map((e) => DropdownMenuItem(
                                    value: e,
                                    child: Text(e,
                                        style: const TextStyle(fontSize: 13))))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) {
                                setSheet(() => kategoriPilih = v);
                              }
                            },
                          ),
                          Row(children: [
                            Expanded(
                                child: TextField(
                                    controller: kategoriBaruCtrl,
                                    decoration: dec('Kategori baru'))),
                            IconButton(
                              icon: const Icon(Icons.add),
                              onPressed: () {
                                if (kategoriBaruCtrl.text.isNotEmpty) {
                                  setSheet(() {
                                    listKategori.add(kategoriBaruCtrl.text);
                                    kategoriPilih = kategoriBaruCtrl.text;
                                    kategoriBaruCtrl.clear();
                                  });
                                }
                              },
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete, color: Colors.red),
                              onPressed: () {
                                setSheet(() {
                                  if (listKategori.length > 1) {
                                    listKategori.remove(kategoriPilih);
                                    kategoriPilih = listKategori.first;
                                  }
                                });
                              },
                            ),
                          ]),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: unitCtrl,
                        decoration: dec('Unit (Biru - auto sama)'),
                        onChanged: (v) {
                          for (var g in satuanPerVarian) {
                            final dasar = g.firstWhere((x) => x.dasar == true,
                                orElse: () => g.first);
                            dasar.namaCtrl.text = v;
                          }
                          setSheet(() => refreshSemuaNominal());
                        },
                      ),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Varian',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      ElevatedButton(
                        onPressed: () => setSheet(() {
                          varianCtrls.add(TextEditingController());
                          hargaCtrls.add(TextEditingController());
                          satuanPerVarian.add(_satuanBaruKosong());
                        }),
                        child: const Text('+Tambah Varian',
                            style: TextStyle(fontSize: 11)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ...varianCtrls.asMap().entries.map((ve) {
                    final gi = ve.key;
                    final grup = satuanPerVarian[gi];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.teal.shade200),
                        borderRadius: BorderRadius.circular(12),
                        color: const Color(0xFFF6FBF8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Text('Varian ${gi + 1}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Colors.teal)),
                            const Spacer(),
                            if (varianCtrls.length > 1)
                              IconButton(
                                icon: const Icon(Icons.close,
                                    color: Colors.red, size: 18),
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                    minWidth: 26, minHeight: 26),
                                onPressed: () => setSheet(() {
                                  varianCtrls.removeAt(gi);
                                  hargaCtrls.removeAt(gi);
                                  satuanPerVarian.removeAt(gi);
                                }),
                              ),
                          ]),
                          const SizedBox(height: 4),
                          TextField(
                            controller: ve.value,
                            decoration: dec('Varian'),
                            onChanged: (v) {
                              tambahKeDaftarSatuan(v);
                              setSheet(() {});
                            },
                          ),
                          _chipSaranForm(
                              _saranVarian(ve.value.text), ve.value, setSheet),
                          const SizedBox(height: 10),
                          Text('Harga ${gi + 1} • Acuan 100%',
                              style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.green)),
                          const SizedBox(height: 4),
                          TextField(
                            controller: hargaCtrls[gi],
                            keyboardType: TextInputType.number,
                            decoration: dec('0'),
                            onChanged: (v) => setSheet(() {
                              for (var x in grup) {
                                refreshNominal(x, hargaTeks: v);
                              }
                            }),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Satuan',
                                  style:
                                      TextStyle(fontWeight: FontWeight.bold)),
                              ElevatedButton(
                                onPressed: () => setSheet(() {
                                  grup.add(SatuanItem(
                                      satuan: unitCtrl.text,
                                      dasar: false,
                                      qty: '1',
                                      isi: '1',
                                      op: '÷',
                                      nominal: '0',
                                      satuanBaru: ''));
                                }),
                                child: const Text('+Tambah Satuan',
                                    style: TextStyle(fontSize: 11)),
                              ),
                            ],
                          ),
                          const Text(
                            'Qty + satuan BIRU, x/÷, isi + unit HIJAU = nominal. Baris bawah (merah) = INFO dari Harga varian ini, bukan dari field Rp.',
                            style: TextStyle(fontSize: 10, color: Colors.grey),
                          ),
                          const SizedBox(height: 6),
                          ...grup.asMap().entries.map((e) {
                            final it = e.value;
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                border: Border.all(color: Colors.grey.shade300),
                                borderRadius: BorderRadius.circular(10),
                                color: Colors.white,
                              ),
                              child: Column(children: [
                                Wrap(
                                  spacing: 4,
                                  runSpacing: 4,
                                  children: [
                                    _AutoField(
                                      controller: it.qtyCtrl,
                                      hint: '1',
                                      angka: true,
                                      min: 44,
                                      max: 70,
                                      onChanged: (_) => setSheet(() {
                                        it.nominalManual = false;
                                        refreshNominal(it,
                                            hargaTeks: hargaCtrls[gi].text);
                                      }),
                                    ),
                                    _AutoField(
                                      controller: it.namaCtrl,
                                      hint: 'satuan',
                                      min: 52,
                                      max: 100,
                                      onTap: () => setSheet(
                                          () => _satuanCtrlDialog = it.namaCtrl),
                                      onChanged: (v) {
                                        if (it.dasar) unitCtrl.text = v;
                                        setSheet(() => refreshNominal(it,
                                            hargaTeks: hargaCtrls[gi].text));
                                      },
                                    ),
                                    SizedBox(
                                      width: 36,
                                      height: 36,
                                      child: InkWell(
                                        onTap: () => setSheet(() {
                                          it.op = it.op == 'x' ? '÷' : 'x';
                                          it.nominalManual = false;
                                          refreshNominal(it,
                                              hargaTeks: hargaCtrls[gi].text);
                                        }),
                                        borderRadius: BorderRadius.circular(18),
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: it.op == '÷'
                                                ? Colors.teal.shade100
                                                : Colors.orange.shade100,
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                                color: Colors.grey.shade400),
                                          ),
                                          child: Center(
                                            child: Text(
                                              it.op,
                                              style: const TextStyle(
                                                  fontSize: 18,
                                                  fontWeight: FontWeight.bold),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    _AutoField(
                                      controller: it.isiCtrl,
                                      hint: 'isi',
                                      angka: true,
                                      min: 44,
                                      max: 70,
                                      onChanged: (_) => setSheet(() {
                                        it.nominalManual = false;
                                        refreshNominal(it,
                                            hargaTeks: hargaCtrls[gi].text);
                                      }),
                                    ),
                                    _AutoField(
                                      controller: it.satuanBaruCtrl,
                                      hint: 'unit',
                                      min: 52,
                                      max: 100,
                                      onTap: () => setSheet(() =>
                                          _satuanCtrlDialog = it.satuanBaruCtrl),
                                      onChanged: (v) {
                                        tambahKeDaftarSatuan(v);
                                        setSheet(() => refreshNominal(it,
                                            hargaTeks: hargaCtrls[gi].text));
                                      },
                                    ),
                                    IconButton(
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(
                                          minWidth: 30, minHeight: 30),
                                      tooltip:
                                          it.dasar ? 'Dasar' : 'Jadikan dasar',
                                      icon: Icon(
                                        it.dasar
                                            ? Icons.check_circle
                                            : Icons.radio_button_unchecked,
                                        color: it.dasar
                                            ? Colors.green
                                            : Colors.grey,
                                        size: 22,
                                      ),
                                      onPressed: () => setSheet(() {
                                        for (var x in grup) {
                                          x.dasar = false;
                                        }
                                        it.dasar = true;
                                        syncUnitDariDasar(grup: gi);
                                        refreshSemuaNominal();
                                      }),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.close,
                                          color: Colors.red, size: 20),
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(
                                          minWidth: 36, minHeight: 36),
                                      tooltip: 'Hapus baris satuan',
                                      onPressed: () => setSheet(() {
                                        if (grup.length > 1) {
                                          grup.removeAt(e.key);
                                        } else {
                                          it.qtyCtrl.clear();
                                          it.namaCtrl.clear();
                                          it.isiCtrl.clear();
                                          it.satuanBaruCtrl.clear();
                                          it.nominalManual = false;
                                          refreshNominal(it,
                                              hargaTeks: hargaCtrls[gi].text);
                                        }
                                      }),
                                    ),
                                  ],
                                ),
                                if ((_satuanCtrlDialog == it.namaCtrl ||
                                        _satuanCtrlDialog ==
                                            it.satuanBaruCtrl) &&
                                    _satuanCtrlDialog != null)
                                  _chipSaranForm(
                                      _saranSatuan(_satuanCtrlDialog!.text),
                                      _satuanCtrlDialog!,
                                      setSheet),
                                const SizedBox(height: 6),
                                TextField(
                                  controller: it.nominalCtrl,
                                  keyboardType: TextInputType.number,
                                  style: const TextStyle(fontSize: 13),
                                  decoration: dec(
                                      'nominal - harga jual per unit hijau (boleh edit)',
                                      prefix: 'Rp '),
                                  onTap: () => it.nominalManual = true,
                                  onChanged: (_) {
                                    it.nominalManual = true;
                                    setSheet(() {});
                                  },
                                ),
                                const SizedBox(height: 4),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFEBEE),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    'INFO: ${teksRumusSatuan(it, hargaTeks: hargaCtrls[gi].text)}',
                                    style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFFB71C1C)),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ]),
                            );
                          }),
                        ],
                      ),
                    );
                  }),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.teal),
                      onPressed: () {
                        final varian = varianCtrls.map((c) => c.text).join(', ');
                        for (var c in varianCtrls) {
                          tambahKeDaftarSatuan(c.text);
                        }
                        for (var g in satuanPerVarian) {
                          for (var x in g) {
                            tambahKeDaftarSatuan(x.satuanBaruCtrl.text);
                          }
                        }
                        setState(() {
                          final hargaListSimpan = hargaCtrls
                              .map((c) =>
                                  c.text.replaceAll(RegExp(r'[^0-9]'), ''))
                              .toList();
                          final satuanPerVarianSimpan = satuanPerVarian
                              .asMap()
                              .entries
                              .map((e) {
                                final namaV = e.key < varianCtrls.length
                                    ? varianCtrls[e.key].text.trim()
                                    : '';
                                return e.value
                                    .where((x) =>
                                        x.namaCtrl.text.trim().isNotEmpty ||
                                        x.satuanBaruCtrl.text.trim().isNotEmpty)
                                    .map((x) => {...x.toMap(), 'varian': namaV})
                                    .toList();
                              })
                              .toList();
                          final gabunganSimpan =
                              satuanPerVarianSimpan.expand((g) => g).toList();
                          final barangBaru = {
                            'kode': kodeCtrl.text,
                            'nama': namaCtrl.text,
                            'kategori': kategoriPilih,
                            'harga1': hargaListSimpan.isEmpty
                                ? ''
                                : hargaListSimpan.first,
                            'hargaList': hargaListSimpan,
                            'satuan': unitCtrl.text,
                            'varian': varian,
                            'satuanList': gabunganSimpan,
                            'satuanPerVarian': satuanPerVarianSimpan,
                          };
                          harga1Ctrl.text =
                              hargaCtrls.isEmpty ? '' : hargaCtrls.first.text;
                          satuanList = gabunganSimpan
                              .map((m) => SatuanItem(
                                    satuan: '${m["satuan"] ?? ''}',
                                    dasar: m["dasar"] == true,
                                    qty: '${m["qty"] ?? ''}',
                                    isi: '${m["isi"] ?? ''}',
                                    op: '${m["op"] ?? 'x'}',
                                    nominal: '${m["nominal"] ?? ''}',
                                    satuanBaru: '${m["satuanBaru"] ?? ''}',
                                  ))
                              .toList();
                          if (edit) {
                            final idx = daftarBarang
                                .indexWhere((x) => x['kode'] == kodeLama);
                            if (idx >= 0) {
                              daftarBarang[idx] = barangBaru;
                            } else {
                              daftarBarang.add(barangBaru);
                            }
                            if (barangDipilih != null &&
                                barangDipilih!['kode'] == kodeLama) {
                              barangDipilih = {
                                'kode': kodeCtrl.text,
                                'nama': namaCtrl.text,
                                'kategori': kategoriPilih,
                                'harga1': hargaListSimpan.isEmpty
                                    ? ''
                                    : hargaListSimpan.first,
                              };
                            }
                          } else {
                            final idxSama = daftarBarang.indexWhere(
                                (x) => x['kode'] == kodeCtrl.text);
                            if (idxSama >= 0) {
                              daftarBarang[idxSama] = barangBaru;
                            } else {
                              daftarBarang.add(barangBaru);
                            }
                            barangDipilih = {
                              'kode': kodeCtrl.text,
                              'nama': namaCtrl.text,
                              'kategori': kategoriPilih,
                              'harga1': hargaListSimpan.isEmpty
                                  ? ''
                                  : hargaListSimpan.first,
                            };
                          }
                        });
                        _simpanSemuaKeDB();
                        Navigator.pop(ctx);
                      },
                      child: Text(
                        edit ? 'Update Barang' : 'Simpan Barang',
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          );
        });
      },
    ).then((_) {
      _diFormTambahBarang = false;
      _satuanCtrlDialog = null;
      draftCtrl.dispose();
      for (final c in eCtrls.values) {
        c.dispose();
      }
    });
  }

  Widget tombol(String label, {Color? bg, Color? fg, bool besar = false, IconData? ikon}) {
    final isDown = tombolDitekan == label && tekanTombol;
    final baseColor = bg ?? Colors.white;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(4.0),
        child: GestureDetector(
          onTapDown: (_) => setState(() {
            tombolDitekan = label;
            tekanTombol = true;
          }),
          onTapUp: (_) {
            setState(() => tekanTombol = false);
            pencet(label);
          },
          onTapCancel: () => setState(() => tekanTombol = false),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 80),
            height: double.infinity,
            transform: Matrix4.translationValues(0, isDown ? 2.5 : 0, 0),
            decoration: BoxDecoration(
              color: isDown ? baseColor.withValues(alpha: 0.85) : baseColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.black26, width: 0.8),
              boxShadow: isDown
                  ? []
                  : [
                      const BoxShadow(
                          color: Color(0xFFB8A888),
                          offset: Offset(0, 4),
                          blurRadius: 0),
                      const BoxShadow(
                          color: Colors.white70,
                          offset: Offset(0, -1),
                          blurRadius: 0),
                    ],
            ),
            child: Center(
              // BACKUP / RESTORE: kalau ada ikon, tampilkan ikon (bukan teks).
              // Tombol lain (ikon == null) tetap lewat jalur Text persis seperti dulu.
              child: ikon != null
                  ? Icon(ikon, color: fg ?? Colors.black, size: 26)
                  : Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: besar ? 16 : 14,
                  fontWeight: FontWeight.w800,
                  color: fg ?? Colors.black,
                  letterSpacing: 0.3,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
  // FIX OFF BIRU: tombol OFF khusus (yang dilingkari kuning).
  // HANYA tampilan: background biru #3FA7FF + ikon HP putih + teks OFF putih.
  // Isi tombol dari widget (Icon + Text, bukan gambar) + FittedBox = adaptive,
  // jadi tidak pernah pecah di ukuran tombol apa pun.
  // LOGIKA TIDAK BERUBAH: GestureDetector + pencet('📴') disalin persis dari
  // tombol(), jadi tetap hanya tutup aplikasi. tombol() sendiri TIDAK diubah.
  Widget _tombolOff() {
    const label = '📴';
    final isDown = tombolDitekan == label && tekanTombol;
    const baseColor = Color(0xFF3FA7FF);
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(4.0),
        child: GestureDetector(
          onTapDown: (_) => setState(() {
            tombolDitekan = label;
            tekanTombol = true;
          }),
          onTapUp: (_) {
            setState(() => tekanTombol = false);
            pencet(label);
          },
          onTapCancel: () => setState(() => tekanTombol = false),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 80),
            height: double.infinity,
            transform: Matrix4.translationValues(0, isDown ? 2.5 : 0, 0),
            decoration: BoxDecoration(
              color: isDown ? baseColor.withValues(alpha: 0.85) : baseColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.black26, width: 0.8),
              boxShadow: isDown
                  ? []
                  : [
                      const BoxShadow(
                          color: Color(0xFFB8A888),
                          offset: Offset(0, 4),
                          blurRadius: 0),
                      const BoxShadow(
                          color: Colors.white70,
                          offset: Offset(0, -1),
                          blurRadius: 0),
                    ],
            ),
            child: const Center(
              child: FittedBox(
                fit: BoxFit.contain,
                child: Padding(
                  padding: EdgeInsets.all(10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.phone_android, color: Colors.white, size: 56),
                      SizedBox(height: 4),
                      Text(
                        'OFF',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: 2,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final headerKalkulator = Container(
      color: const Color(0xFF1A1A1A),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      child: Column(children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'BASKORO WINGCHUN',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.bold),
            ),
            GestureDetector(
              onTap: dialogBabe,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.amber,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white, width: 1.2),
                ),
                child: const Text(
                  'BABE•INFO',
                  style: TextStyle(
                      color: Colors.black,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.2),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Container(
          height: 12,
          decoration: BoxDecoration(
            color: const Color(0xFF3A2A1A),
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: Colors.black54),
          ),
          child: Row(
            children: List.generate(
              5,
              (_) => Expanded(
                child: Container(
                  margin:
                      const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                  color: const Color(0xFF5A3D22),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        // LAYAR FINAL: pojok ROUNDED 18, bukan siku, bukan miring ___/.
        // Tanpa centang hijau, tanpa kilau kaca — layar bersih, cuma angka + teks.
        Container(
          decoration: const BoxDecoration(
            boxShadow: [
              BoxShadow(
                color: Color(0x40000000),
                blurRadius: 6,
                offset: Offset(0, 3),
              ),
              BoxShadow(
                color: Color(0xB3FFFFFF),
                blurRadius: 2,
                offset: Offset(0, -1),
              ),
            ],
          ),
          child: ClipPath(
            clipper: _ClipRounded18(),
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFFF2F7E6),
                    Color(0xFFDDE8D0),
                    Color(0xFFC9D9AE),
                  ],
                ),
              ),
              child: Stack(
              children: [
                Column(children: [
            SizedBox(
              height: 16,
              width: double.infinity,
              child: Align(
                alignment: Alignment.centerRight,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    _layarAtasCasio(),
                    style: const TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                        fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
            SizedBox(
              height: 36,
              width: double.infinity,
              child: Align(
                alignment: Alignment.centerRight,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    _layarBawahCasio(),
                    style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.bold,
                        color: Colors.black),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 2),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _teksBarisTapLayar(),
                style: const TextStyle(fontSize: 11, color: Colors.black87),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
                ]),
              ],
            ),
          ),
        ),
        ),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: ElevatedButton.icon(
              icon: const Icon(Icons.receipt_long, size: 16),
              label: const Text('NOTA', style: TextStyle(fontSize: 12)),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 8),
              ),
              onPressed: _tampilNota,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: ElevatedButton.icon(
              icon: const Icon(Icons.share, size: 16),
              label: const Text('SHARE', style: TextStyle(fontSize: 12)),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1F2A44),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 8),
              ),
              onPressed: _kirimWA,
            ),
          ),
        ]),
      ]),
    );
    return Scaffold(
      backgroundColor: const Color(0xFF1A1A1A),
      body: SafeArea(
        child: poTerbuka
            ? Column(children: [
                headerKalkulator,
                Expanded(child: _panelDaftarItemPO()),
                if (_modeKeyboard != 0)
                  SizedBox(
                    height: 250,
                    child: Container(
                      color: const Color(0xFFF2EDD8),
                      child: _areaTombolBawah(),
                    ),
                  ),
              ])
            : Column(children: [
                headerKalkulator,
                _stripTengah(),
                if (_mrtTerbuka) _stripMRT(),
                _panelForm(),
                Expanded(
                  child: Container(
                    color: const Color(0xFFF2EDD8),
                    child: _areaTombolBawah(),
                  ),
                ),
              ]),
      ),
    );
  }
}

// Clipper layar kalkulator FINAL: semua pojok ROUNDED 18, bukan siku, bukan miring.
// Tidak ada lagi _ClipMiring35, tidak ada lagi centang hijau di layar.
class _ClipRounded18 extends CustomClipper<Path> {
  const _ClipRounded18();
  @override
  Path getClip(Size size) {
    return Path()
      ..addRRect(RRect.fromRectAndRadius(
          Offset.zero & size, const Radius.circular(18)));
  }

  @override
  bool shouldReclip(_ClipRounded18 oldClipper) => false;
}

// Jembatan Flutter -> homescreen widget Android. Sengaja ditaruh di file
// ini (bukan file terpisah) supaya home_daftar_po.dart cukup 1 file saja:
// tidak ada lagi error uri_does_not_exist kalau file pendamping lupa ke-copy.





/// Jembatan Flutter -> homescreen widget Android.
///
/// Cara kerja:
/// 1. Flutter merakit snapshot arsip PO jadi JSON (kastamer -> tanggal -> PO,
///    bentuk datar karena RemoteViews tidak bisa expand/collapse).
/// 2. JSON disimpan ke SharedPreferences key 'po_widget_data'.
///    File-nya 'FlutterSharedPreferences', key tersimpan 'flutter.po_widget_data'.
///    Sisi Kotlin membaca file + key yang sama persis.
/// 3. Flutter memanggil MethodChannel 'po_widget' -> 'update' supaya provider
///    langsung refresh, tanpa menunggu updatePeriodMillis 30 menit.
/// 4. Saat PO di-tap di widget, MainActivity menulis dbId PO itu ke key
///    'po_widget_buka_dbid'. [ambilPoDibuka] membacanya sekali lalu menghapus,
///    supaya tidak terbuka berulang-ulang tiap aplikasi dibuka.
class PoHomescreenSync {
  static const _channel = MethodChannel('po_widget');
  static const _keyData = 'po_widget_data';
  static const _keyBuka = 'po_widget_buka_dbid';
  static const _keyAksi = 'po_widget_aksi';

  /// V20: kembalikan filter widget ke default (Hari ini + semua
  /// customer). Dipanggil tombol OFF sebelum aplikasi ditutup.
  static Future<void> resetFilterWidget() async {
    try {
      await _channel.invokeMethod('reset_filter');
    } catch (_) {
      // Channel belum siap: widget tetap reset sendiri saat hari berganti.
    }
  }

  /// Kirim snapshot [_poTersimpan] ke homescreen widget.
  /// Panggil setiap kali arsip berubah: sesudah _muatDariDB, sesudah simpan PO,
  /// sesudah hapus PO.
  static Future<void> simpan(List<Map<String, dynamic>> poTersimpan) async {
    try {
      final rows = <Map<String, dynamic>>[];
      var totalSemua = 0.0;
      var jumlahPo = 0;

      // Urutan dari _poTersimpan dipertahankan (terbaru dulu).
      // V18 FILTER WIDGET: batas dinaikkan 100 -> 1000 PO terbaru
      // supaya search tanggal/range/customer dan omset widget tidak
      // diam-diam kehilangan PO lama. Snapshot tetap dibatasi supaya
      // SharedPreferences dan refresh widget tidak terlalu berat.
      final daftar = poTersimpan.take(1000).toList();

      // Kelompokkan: kastamer -> tanggal (per hari) -> PO.
      final perKastamer = <String, Map<String, List<Map<String, dynamic>>>>{};
      for (final po in daftar) {
        final kastamer = ('${po['pelanggan'] ?? ''}').trim();
        // Arsip widget: tanpa nama -> grup 'kastamer'. Data PO-nya tetap
        // 'Tanpa Nama', jadi form PO / nota / PDF tidak berubah.
        final kunciKastamer = kastamer.isEmpty || kastamer == 'Tanpa Nama'
            ? 'kastamer'
            : kastamer;
        final tanggalMentah = ('${po['tanggal'] ?? ''}').trim();
        final parsed = DateTime.tryParse(tanggalMentah);
        final kunciTanggal = tanggalMentah.isEmpty
            ? 'Tanpa Tanggal'
            : (parsed != null
                ? '${parsed.day.toString().padLeft(2, '0')}/${parsed.month.toString().padLeft(2, '0')}/${parsed.year}'
                : tanggalMentah);
        perKastamer.putIfAbsent(kunciKastamer, () => {});
        perKastamer[kunciKastamer]!.putIfAbsent(kunciTanggal, () => []);
        perKastamer[kunciKastamer]![kunciTanggal]!.add(po);
      }

      for (final entriKastamer in perKastamer.entries) {
        final totalKastamer = entriKastamer.value.values
            .expand((l) => l)
            .fold<double>(
                0, (a, po) => a + ((po['total'] as num?)?.toDouble() ?? 0));
        rows.add({
          't': 'k', // header kastamer
          'nama': entriKastamer.key,
          'total': totalKastamer,
          // V23: hitungan folder untuk widget (kastamer = jumlah tanggal).
          'jumlahTanggal': entriKastamer.value.length,
        });
        for (final entriTanggal in entriKastamer.value.entries) {
          final totalTanggal = entriTanggal.value.fold<double>(0,
              (a, po) => a + ((po['total'] as num?)?.toDouble() ?? 0));
          rows.add({
            't': 'd', // subheader tanggal
            // V23: 'nama' WAJIB — Provider V10/V11 menyaring baris
            // tanggal pakai kunci "k:<nama>". Tanpa ini, tanggal tidak
            // pernah tampil (bug V22: baris 'd' tidak punya 'nama').
            'nama': entriKastamer.key,
            'tanggal': entriTanggal.key,
            'total': totalTanggal,
            // V23: hitungan folder untuk widget (tanggal = jumlah PO).
            'jumlahPo': entriTanggal.value.length,
          });
          for (final po in entriTanggal.value) {
            final total = ((po['total'] as num?)?.toDouble() ?? 0);
            totalSemua += total;
            jumlahPo++;
            rows.add({
              't': 'p', // daun PO, bisa di-tap
              'dbId': po['dbId'],
              'nomor': '${po['nomor'] ?? ''}',
              // Daun PO tampilkan label grupnya, jadi PO tanpa nama di widget
              // tampil 'kastamer', bukan 'Tanpa Nama'.
              'pelanggan': entriKastamer.key,
              // V23: 'tanggal' WAJIB — Provider menyaring daun PO pakai
              // kunci "d:<kastamer>|<tanggal>". Tanpa ini, PO tidak
              // pernah tampil (bug V22: baris 'p' tidak punya 'tanggal').
              'tanggal': entriTanggal.key,
              'total': total,
              'jumlahItem': (po['items'] as List?)?.length ?? 0,
              // V23: dicek bisa bool (baru) atau 0/1 (dari DB).
              // '== true' saja bikin ikon cek selalu mati sesudah
              // muat ulang, karena DB menyimpan dicek sebagai 1.
              'dicek': po['dicek'] == true || po['dicek'] == 1,
            });
          }
        }
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          _keyData,
          jsonEncode({
            'jumlahPo': jumlahPo,
            'totalSemua': totalSemua,
            'rows': rows,
          }));
      // Picu provider Kotlin untuk refresh sekarang juga.
      try {
        await _channel.invokeMethod('update');
      } catch (_) {
        // MethodChannel belum siap (misal di test) -> widget tetap ke-update
        // lewat updatePeriodMillis 30 menit.
      }
    } catch (_) {
      // Sync widget tidak boleh menggagalkan simpan PO.
    }
  }

  /// Baca dbId PO yang di-tap di homescreen widget, sekali saja.
  /// Dipanggil sekali sesudah _muatDariDB di initState.
  /// Kembalikan null kalau tidak ada tap dari widget.
  static Future<int?> ambilPoDibuka() async {
    final prefs = await SharedPreferences.getInstance();
    // V25 FIX TAP WIDGET (lingkaran kuning): reload() WAJIB.
    // SharedPreferences plugin menyimpan cache di memori Dart sejak
    // pertama dibuka. Tap ikon widget ditulis Kotlin ke file yang sama,
    // tapi TIDAK PERNAH masuk cache Dart selama aplikasi masih hidup
    // di belakang (warm start = kasus paling sering). Tanpa reload(),
    // Dart baca cache lama -> dbId null -> tap dibuang -> aplikasi
    // cuma kebuka, aksi edit/preview/pdf/hapus/cek tidak pernah jalan.
    await prefs.reload();
    final dbId = prefs.getInt(_keyBuka);
    if (dbId != null) {
      await prefs.remove(_keyBuka);
    }
    return dbId;
  }

  /// Baca aksi PO yang di-tap di widget (edit/preview/pdf/hapus/buka),
  /// sekali saja. Dipasangkan dengan [ambilPoDibuka]: MainActivity menulis
  /// keduanya dari intent yang sama.
  static Future<String?> ambilAksiDibuka() async {
    final prefs = await SharedPreferences.getInstance();
    // V25: alasan sama seperti ambilPoDibuka — aksi ditulis Kotlin,
    // tanpa reload() Dart baca cache lama (null / aksi tap sebelumnya).
    await prefs.reload();
    final aksi = prefs.getString(_keyAksi);
    if (aksi != null) {
      await prefs.remove(_keyAksi);
    }
    return aksi;
  }
}
