// ignore_for_file: avoid_print
// tool/cek_file_terpakai.dart
// IKHTISAR FILE TERPAKAI — jalan di CI (GitHub Actions) & di laptop.
// Cara jalan: dart tool/cek_file_terpakai.dart
//
// Cara kerja: baca semua file .dart di lib/ dan test/, lalu telusuri
// import / export / part dari titik masuk (lib/main.dart + semua file test).
// File yang terjangkau dari titik masuk = TERPAKAI.
// File yang tidak terjangkau = TIDAK TERPAKAI (kandidat hapus).
//
// + 2 SEKSI KURASI (tidak dihitung dari graf, tapi dari daftar inti yang
//   sudah disepakati untuk kalkulator + homescreen widget):
//   - FILE INTI lib/: daftar inti dikurasi, dicek ada/tidak di disk dan
//     terdeteksi terpakai/tidak. Kalau file inti TIDAK terdeteksi terpakai,
//     itu peringatan — JANGAN langsung hapus, cek import-nya dulu.
//   - FILE android/ PEMBUAT HOMESCREEN WIDGET: hanya file pembuat widget,
//     BUKAN file android bawaan (AndroidManifest, build.gradle, dll).
//     Dicek ada/tidak di disk.
//
// + SEKSI BEKAL PINDAH APK (V2, 11 Des 2026): kalau fitur ini mau
//   dipasang ke APK/project lain, cek juga 3 hal di luar file .dart:
//   1) package di pubspec.yaml — dihitung OTOMATIS dari semua import
//      `package:` di file lib/ yang terpakai. Package yang dipakai kode
//      tapi belum ada di pubspec = ❌ (pub get lolos, analyze gagal).
//   2) baris wajib AndroidManifest.xml (izin Bluetooth, receiver widget,
//      service widget).
//   3) nama package Kotlin (baris `package ...` di file .kt) harus sama
//      dengan `namespace` di android/app/build.gradle.kts. Di APK lain
//      namespace-nya beda, jadi baris package .kt + nama folder kotlin
//      wajib disesuaikan.
//
// Script ini HANYA menampilkan ikhtisar, TIDAK menghapus file apa-apa,
// dan TIDAK membuat CI gagal (exit 0 walau ada file tidak terpakai).
// Kalau mau CI gagal bila ada file tidak terpakai, ubah
// _gagalBilaAdaSampah di bawah jadi true.

import 'dart:io';

const _gagalBilaAdaSampah = false;

// ---------------------------------------------------------------------------
// DAFTAR KURASI — file inti kalkulator + homescreen widget.
// Diubah hanya kalau struktur file inti berubah.
// ---------------------------------------------------------------------------

// lib/ inti: terjangkau dari lib/main.dart (lihat tabel di bawah).
const _libInti = [
  'lib/main.dart', // Entry point
  'lib/core/theme.dart', // Tema
  'lib/core/router.dart', // Rute ke halaman
  'lib/core/formatter.dart', // Format Rupiah backtick
  'lib/core/po_database.dart', // Database PO
  'lib/core/backup_bskr.dart', // Backup/restore .bskr
  'lib/features/po/home_daftar_po.dart', // Kalkulator + daftar PO (V34)
  'lib/features/po/po_models.dart', // Model PO
  'lib/features/po/keterangan_step.dart', // Kolom Keterangan step di nota
  'lib/features/po/po_provider.dart', // State PO
  'lib/features/po/parse_cepat.dart', // Parse CPS
  'lib/features/po/draft_kilat.dart', // LS Kilat: parser draft @varian/+satuan
  'lib/features/po/cps_lambang.dart', // CPS Lambang: parser baris berpenanda simbol
  'lib/features/po/input_po_page.dart', // Halaman input PO
  'lib/features/po/detail_po_page.dart', // Halaman detail PO
  'lib/features/customer/customer_provider.dart', // Data pelanggan + WA
  'lib/features/customer/daftar_orang_page.dart', // Daftar orang
  'lib/features/nota/nota_pdf.dart', // PDF nota
  'lib/features/nota/nota_preview.dart', // Preview nota
  'lib/features/nota/nota_thermal.dart', // Print thermal (struk 58/76/80/112mm)
  'lib/features/nota/printer_bluetooth.dart', // Print thermal langsung via Bluetooth (ESC/POS)
  'lib/features/nota/nota_hash.dart', // Segel faktur (HMAC)
  'lib/features/nota/nota_pengaman.dart', // Papan merah + tanda AI
  'lib/features/nota/nota_pola_aman.dart', // Guilloche, microtext, terbilang, watermark
  'lib/features/calculator/po_calculator.dart', // Mesin hitung (ditarik nota + po_provider)
];

// Hasil generate build_runner — jangan edit manual, dibuat ulang CI.
const _libHasilGenerate = [
  'lib/features/po/po_models.freezed.dart',
  'lib/features/po/po_models.g.dart',
];

// android/ inti: HANYA file pembuat homescreen widget.
// MainActivity.kt masuk daftar hanya untuk bagian patch-nya:
// onNewIntent + MethodChannel po_widget_tap (penerus tap widget ke Flutter).
// strings.xml masuk daftar hanya untuk 1 string: deskripsi_widget_po.
const _androidWidget = [
  'android/app/src/main/kotlin/com/example/kalkulator_po/PoWidgetProvider.kt', // Otak widget
  'android/app/src/main/kotlin/com/example/kalkulator_po/PoWidgetService.kt', // Isi daftar widget yang bisa di-scroll (V17)
  'android/app/src/main/kotlin/com/example/kalkulator_po/PoWidgetFilter.kt', // Filter tanggal/customer/omset (V18)
  'android/app/src/main/kotlin/com/example/kalkulator_po/PoWidgetFilterActivity.kt', // Popup kalender + search customer (V18)
  'android/app/src/main/kotlin/com/example/kalkulator_po/MainActivity.kt', // Patch po_widget_tap
  'android/app/src/main/res/layout/po_widget_layout.xml', // Layout utama widget
  'android/app/src/main/res/layout/po_widget_row_kastamer.xml', // Baris folder kastamer
  'android/app/src/main/res/layout/po_widget_row_tanggal.xml', // Baris folder tanggal
  'android/app/src/main/res/layout/po_widget_row_po.xml', // Baris PO
  'android/app/src/main/res/xml/po_widget_info.xml', // Info widget (Arsip PO)
  'android/app/src/main/res/values/strings.xml', // Hanya string deskripsi_widget_po
  'android/app/src/main/res/drawable/ic_po_cek_off.xml', // Ikon cek mati
  'android/app/src/main/res/drawable/ic_po_cek_on.xml', // Ikon cek hidup
  'android/app/src/main/res/drawable/ic_folder_biru.xml', // Ikon folder biru
  'android/app/src/main/res/drawable/ic_folder_kuning.xml', // Ikon folder kuning
  'android/app/src/main/res/drawable/po_widget_filter_box.xml', // Kotak filter tanggal/customer
  'android/app/src/main/res/drawable/po_widget_filter_omset.xml', // Kotak omset
  'android/app/src/main/res/drawable/ic_widget_calendar.xml', // Ikon tanggal
  'android/app/src/main/res/drawable/ic_widget_search.xml', // Ikon search customer
  'android/app/src/main/res/drawable/ic_widget_chart.xml', // Ikon omset
  'android/app/src/main/res/drawable/po_widget_folder_customer_bg.xml', // Sentuh folder biru (V19)
  'android/app/src/main/res/drawable/po_widget_folder_tanggal_bg.xml', // Sentuh folder kuning (V19)
];

// Baris yang WAJIB ada di AndroidManifest.xml (dicari sebagai teks).
const _manifestWajib = {
  'android.permission.BLUETOOTH"': 'Izin Bluetooth (Android 11 ke bawah)',
  'android.permission.BLUETOOTH_ADMIN"': 'Izin Bluetooth admin (Android 11 ke bawah)',
  'android.permission.BLUETOOTH_CONNECT"': 'Izin sambung printer (Android 12+)',
  'android.permission.BLUETOOTH_SCAN"': 'Izin cari perangkat (Android 12+)',
  '.PoWidgetProvider"': 'Receiver widget Arsip PO',
  '.PoWidgetService"': 'Service daftar widget (scroll)',
  '.PoWidgetFilterActivity"': 'Popup filter kalender/customer widget',
  'android.permission.BIND_REMOTEVIEWS"': 'Izin service widget',
  '@xml/po_widget_info"': 'Info widget',
};

// Normalisasi path jadi bentuk folder/file.dart (buang ./ dan ../).
String _norm(String p) {
  final parts = <String>[];
  for (final seg in p.replaceAll('\\', '/').split('/')) {
    if (seg == '.' || seg.isEmpty) continue;
    if (seg == '..') {
      if (parts.isNotEmpty) parts.removeLast();
    } else {
      parts.add(seg);
    }
  }
  return parts.join('/');
}

// Baca nama package dari pubspec.yaml (misal po_kalkulator_p2p).
String _namaPackage() {
  final pub = File('pubspec.yaml');
  if (!pub.existsSync()) return 'po_kalkulator_p2p';
  for (final line in pub.readAsLinesSync()) {
    final t = line.trim();
    if (t.startsWith('name:')) return t.substring('name:'.length).trim();
  }
  return 'po_kalkulator_p2p';
}

// Buang komentar // dan /* */ supaya import yang dikomentari tidak kehitung.
String _buangKomentar(String text) {
  text = text.replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '');
  text = text.replaceAll(RegExp(r'//.*'), '');
  return text;
}

// Ubah sebuah import jadi path file. null = bukan file project (dart: / package luar).
String? _resolve(String dari, String uri, String namaPkg) {
  if (uri.startsWith('dart:')) return null;
  if (uri.startsWith('package:')) {
    final rest = uri.substring('package:'.length);
    final slash = rest.indexOf('/');
    if (slash < 0) return null;
    final pkg = rest.substring(0, slash);
    if (pkg != namaPkg) return null; // package luar (flutter, riverpod, dst) -> abaikan
    return _norm('lib/${rest.substring(slash + 1)}');
  }
  // Import relatif: gabung dengan folder file yang meng-import.
  final dir = dari.contains('/') ? dari.substring(0, dari.lastIndexOf('/') + 1) : '';
  return _norm('$dir$uri');
}

void main() {
  final namaPkg = _namaPackage();

  // 1. Kumpulkan semua file .dart di lib/ dan test/.
  final files = <String>{};
  for (final dirName in ['lib', 'test']) {
    final dir = Directory(dirName);
    if (!dir.existsSync()) continue;
    for (final f in dir.listSync(recursive: true)) {
      if (f is File && f.path.endsWith('.dart')) files.add(_norm(f.path));
    }
  }

  // 2. Bangun graf: file -> file yang di-import-nya, dan sebaliknya.
  final importsOf = <String, Set<String>>{};
  final importedBy = <String, Set<String>>{};
  final takKetemu = <String, Set<String>>{};
  for (final f in files) {
    importsOf[f] = {};
    importedBy[f] = {};
  }
  final pola = RegExp(r'''(?:import|export|part)\s+['"]([^'"]+)['"]''');
  for (final f in files) {
    final text = _buangKomentar(File(f).readAsStringSync());
    for (final m in pola.allMatches(text)) {
      final target = _resolve(f, m.group(1)!, namaPkg);
      if (target == null) continue;
      if (files.contains(target)) {
        importsOf[f]!.add(target);
        importedBy[target]!.add(f);
      } else {
        takKetemu.putIfAbsent(f, () => {}).add(m.group(1)!);
      }
    }
  }

  // 3. Titik masuk: lib/main.dart + semua file test.
  final entry = files.where((f) => f == 'lib/main.dart' || f.startsWith('test/')).toSet();

  // 4. Telusuri dari titik masuk.
  final terpakai = <String>{};
  final antri = [...entry];
  while (antri.isNotEmpty) {
    final cur = antri.removeLast();
    if (!terpakai.add(cur)) continue;
    for (final dep in importsOf[cur] ?? {}) {
      if (!terpakai.contains(dep)) antri.add(dep);
    }
  }
  final tidakTerpakai = files.difference(terpakai).toList()..sort();
  final terpakaiUrut = terpakai.toList()..sort();

  // 5. Cetak ikhtisar.
  print('==================================================');
  print('IKHTISAR FILE TERPAKAI (dari lib/main.dart + test)');
  print('Package: $namaPkg | Total file .dart: ${files.length}');
  print('==================================================');
  print('');
  print('--- TERPAKAI (${terpakaiUrut.length} file) ---');
  for (final f in terpakaiUrut) {
    print('  ✅ $f');
  }
  print('');
  print('--- TIDAK TERPAKAI (${tidakTerpakai.length} file) ---');
  print('    (tidak terjangkau dari main.dart / test = kandidat hapus,');
  print('     TAPI cek dulu dengan Ctrl+Shift+F sebelum menghapus!)');
  for (final f in tidakTerpakai) {
    print('  ❌ $f');
    final pengimport = importedBy[f]!;
    if (pengimport.isNotEmpty) {
      print('       diimport oleh: ${pengimport.join(", ")}');
    } else {
      print('       tidak diimport siapa-siapa');
    }
  }
  print('');
  if (takKetemu.isNotEmpty) {
    print('--- IMPORT PUTUS (${takKetemu.length} file meng-import file yang tidak ada) ---');
    for (final e in takKetemu.entries) {
      print('  ⚠️ ${e.key} -> ${e.value.join(", ")}');
    }
    print('');
  }

  // 6. SEKSI KURASI — FILE INTI lib/ (daftar inti, bukan hasil graf).
  print('--- FILE INTI lib/ (kurasi, ${ _libInti.length} file) ---');
  print('    File inti yang HILANG dari disk atau TIDAK terdeteksi terpakai');
  print('    = peringatan, JANGAN langsung hapus — cek import-nya dulu.');
  var intiHilang = 0;
  var intiTakTerdeteksi = 0;
  for (final f in _libInti) {
    final ada = File(f).existsSync();
    final kedeteksi = terpakai.contains(f);
    if (!ada) intiHilang++;
    if (ada && !kedeteksi) intiTakTerdeteksi++;
    final status = !ada
        ? '❌ HILANG dari disk'
        : kedeteksi
            ? '✅ ada + terdeteksi terpakai'
            : '⚠️ ada tapi TIDAK terdeteksi terpakai (cek import!)';
    print('  $status — $f');
  }
  print('    Hasil generate build_runner (${_libHasilGenerate.length} file, jangan edit manual):');
  for (final f in _libHasilGenerate) {
    final ada = File(f).existsSync();
    print('  ${ada ? "✅ ada" : "⚠️ belum ada (dibuat build_runner di CI)"} — $f');
  }
  print('');

  // 7. SEKSI KURASI — FILE android/ PEMBUAT HOMESCREEN WIDGET.
  print('--- FILE android/ PEMBUAT HOMESCREEN WIDGET (kurasi, ${_androidWidget.length} file) ---');
  print('    Hanya file pembuat widget — BUKAN file android bawaan');
  print('    (AndroidManifest, build.gradle, styles.xml, mipmap, dll).');
  var widgetHilang = 0;
  for (final f in _androidWidget) {
    final ada = File(f).existsSync();
    if (!ada) widgetHilang++;
    print('  ${ada ? "✅ ada" : "❌ HILANG"} — $f');
  }
  print('');

  // 8. SEKSI BEKAL PINDAH APK — pubspec, manifest, package Kotlin.
  print('--- BEKAL PINDAH KE APK LAIN ---');
  // 8a. Package luar yang di-import file lib/ terpakai.
  final pubspec = File('pubspec.yaml').existsSync()
      ? File('pubspec.yaml').readAsStringSync()
      : '';
  final terdaftar = <String>{};
  for (final m in RegExp(r'^  ([a-z0-9_]+):', multiLine: true).allMatches(pubspec)) {
    terdaftar.add(m.group(1)!);
  }
  final pakaiPkg = <String, Set<String>>{};
  final polaPkg = RegExp(r'''import\s+['"]package:([a-z0-9_]+)/''');
  for (final f in terpakaiUrut.where((f) => f.startsWith('lib/'))) {
    final text = _buangKomentar(File(f).readAsStringSync());
    for (final m in polaPkg.allMatches(text)) {
      final pkg = m.group(1)!;
      if (pkg == namaPkg || pkg == 'flutter') continue;
      pakaiPkg.putIfAbsent(pkg, () => {}).add(f);
    }
  }
  var pkgHilang = 0;
  final urutPkg = pakaiPkg.keys.toList()..sort();
  print('  pubspec.yaml — ${urutPkg.length} package dipakai kode lib/:');
  for (final pkg in urutPkg) {
    final ada = terdaftar.contains(pkg);
    if (!ada) pkgHilang++;
    print('  ${ada ? "✅ ada" : "❌ BELUM di pubspec"} — $pkg'
        '${ada ? "" : "  (dipakai: ${pakaiPkg[pkg]!.join(", ")})"}');
  }
  print('    Catatan: dependency_overrides (archive, image) & dev_dependencies');
  print('    (build_runner, freezed, json_serializable, hive_generator) ikut disalin.');

  // 8b. Baris wajib AndroidManifest.
  const pManifest = 'android/app/src/main/AndroidManifest.xml';
  final manifest = File(pManifest).existsSync()
      ? File(pManifest).readAsStringSync()
      : '';
  var manifestHilang = 0;
  print('  $pManifest — ${_manifestWajib.length} baris wajib:');
  for (final e in _manifestWajib.entries) {
    final ada = manifest.contains(e.key);
    if (!ada) manifestHilang++;
    print('  ${ada ? "✅ ada" : "❌ HILANG"} — ${e.value}');
  }

  // 8c. package Kotlin harus sama dengan namespace build.gradle.kts.
  const pGradle = 'android/app/build.gradle.kts';
  final gradle = File(pGradle).existsSync() ? File(pGradle).readAsStringSync() : '';
  final ns = RegExp(r'namespace\s*=\s*"([^"]+)"').firstMatch(gradle)?.group(1) ?? '?';
  var kotlinBeda = 0;
  print('  Kotlin vs namespace ($ns):');
  for (final f in _androidWidget.where((f) => f.endsWith('.kt'))) {
    if (!File(f).existsSync()) continue;
    final pk = RegExp(r'^package\s+([\w.]+)', multiLine: true)
            .firstMatch(File(f).readAsStringSync())
            ?.group(1) ??
        '?';
    final cocok = pk == ns;
    if (!cocok) kotlinBeda++;
    print('  ${cocok ? "✅ cocok" : "❌ BEDA ($pk)"} — ${f.split('/').last}');
  }
  print('');

  // 9. Ringkasan akhir.
  print('==================================================');
  print('RINGKASAN: terpakai ${terpakaiUrut.length} | tidak terpakai ${tidakTerpakai.length} | '
      'inti lib hilang $intiHilang | inti lib tak terdeteksi $intiTakTerdeteksi | '
      'widget android hilang $widgetHilang');
  print('BEKAL PINDAH: package belum di pubspec $pkgHilang | '
      'baris manifest hilang $manifestHilang | package kotlin beda $kotlinBeda');
  print('==================================================');
  if (tidakTerpakai.isNotEmpty && _gagalBilaAdaSampah) exit(1);
}
