import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ===========================================================================
// PRINT LANGSUNG VIA BLUETOOTH (ESC/POS) — 2026-12-10
//
// Bahasa manusia:
// 1. Printer thermal Bluetooth (58/80 mm) mengerti "bahasa" ESC/POS:
//    deretan angka (byte). Huruf biasa = kode ASCII-nya, ditambah
//    beberapa perintah khusus: mulai (ESC @), tebal on/off (ESC E),
//    maju kertas (ESC d), potong kertas (GS V).
// 2. escPosStruk() mengubah baris teks struk (dari barisStruk) jadi byte.
// 3. printViaBluetooth() minta izin Bluetooth, cek Bluetooth nyala,
//    pilih printer yang SUDAH DI-PAIRING di Pengaturan HP, sambung, kirim.
//    Printer terakhir disimpan, jadi besok tinggal tap Print.
//
// Bandingan C++: mirip menulis std::vector<uint8_t> lalu fwrite() ke port
// serial printer. Byte 0x1B (27) = ESC, 0x1D (29) = GS, 0x0A (10) = enter.
// ===========================================================================

const _kunciMac = 'thermal_printer_mac';
const _kunciNama = 'thermal_printer_nama';

const _esc = 0x1B;
const _gs = 0x1D;
const _lf = 0x0A;

/// Baris struk -> byte ESC/POS. Murni (tanpa Bluetooth), jadi bisa dites.
/// Baris 0-1 (nama toko + baris kedua) dan baris TOTAL dicetak tebal,
/// sama seperti PDF thermal.
List<int> escPosStruk(List<String> baris) {
  final out = <int>[_esc, 0x40]; // ESC @ = reset printer
  for (var i = 0; i < baris.length; i++) {
    final tebal = i < 2 || baris[i].contains('TOTAL');
    if (tebal) out.addAll([_esc, 0x45, 1]); // ESC E 1 = tebal
    // Printer murah cuma kenal huruf ASCII dasar; selain itu jadi '?'.
    for (final r in baris[i].runes) {
      out.add(r >= 0x20 && r < 0x7F ? r : 0x3F);
    }
    out.add(_lf);
    if (tebal) out.addAll([_esc, 0x45, 0]); // tebal off
  }
  out.addAll([_esc, 0x64, 4]); // ESC d 4 = maju 4 baris (buat sobek)
  out.addAll([_gs, 0x56, 0x42, 0]); // GS V = potong (kalau ada pisau)
  return out;
}

/// Printer tersimpan (nama), atau null kalau belum pernah pilih.
Future<String?> namaPrinterTersimpan() async {
  final p = await SharedPreferences.getInstance();
  return p.getString(_kunciNama);
}

/// Pilih printer dari daftar yang sudah di-pairing. null = batal.
Future<BluetoothInfo?> pilihPrinter(
  BuildContext context,
  void Function(String) lapor,
) async {
  final siap = await _siapkanBluetooth(lapor);
  if (!siap || !context.mounted) return null;
  final daftar = await PrintBluetoothThermal.pairedBluetooths.timeout(
    const Duration(seconds: 10),
    onTimeout: () => [],
  );
  if (!context.mounted) return null;
  if (daftar.isEmpty) {
    lapor(
      'Belum ada printer. Pairing dulu printernya di Pengaturan > Bluetooth HP.',
    );
    return null;
  }
  final pilih = await showDialog<BluetoothInfo>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('Pilih Printer Bluetooth'),
      children: [
        for (final d in daftar)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, d),
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.print),
              title: Text(d.name.isEmpty ? '(tanpa nama)' : d.name),
              subtitle: Text(d.macAdress),
            ),
          ),
      ],
    ),
  );
  if (pilih != null) {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kunciMac, pilih.macAdress);
    await p.setString(_kunciNama, pilih.name);
  }
  return pilih;
}

/// Kirim struk ke printer. true = terkirim.
Future<bool> printViaBluetooth(
  BuildContext context,
  List<String> baris,
  void Function(String) lapor,
) async {
  if (!Platform.isAndroid) {
    lapor('Print Bluetooth hanya untuk Android.');
    return false;
  }
  final siap = await _siapkanBluetooth(lapor);
  if (!siap || !context.mounted) return false;

  final p = await SharedPreferences.getInstance();
  var mac = p.getString(_kunciMac);
  if (mac == null || mac.isEmpty) {
    if (!context.mounted) return false;
    final d = await pilihPrinter(context, lapor);
    if (d == null) return false;
    mac = d.macAdress;
  }

  // Sambung (kalau belum). Diberi batas waktu supaya tidak muter terus
  // kalau printer mati / di luar jangkauan.
  var nyambung = await PrintBluetoothThermal.connectionStatus.timeout(
    const Duration(seconds: 5),
    onTimeout: () => false,
  );
  if (!nyambung) {
    lapor('Menyambung ke printer...');
    nyambung = await PrintBluetoothThermal.connect(
      macPrinterAddress: mac,
    ).timeout(const Duration(seconds: 15), onTimeout: () => false);
  }
  if (!nyambung) {
    lapor(
      'Gagal nyambung. Pastikan printer nyala & dekat, atau tap "Ganti printer".',
    );
    return false;
  }
  final ok = await PrintBluetoothThermal.writeBytes(
    escPosStruk(baris),
  ).timeout(const Duration(seconds: 20), onTimeout: () => false);
  lapor(ok ? 'Struk terkirim ke printer.' : 'Gagal kirim ke printer.');
  return ok;
}

// Izin "Perangkat di sekitar" (Android 12+) + Bluetooth harus nyala.
Future<bool> _siapkanBluetooth(void Function(String) lapor) async {
  final izin = await Permission.bluetoothConnect.request();
  if (!izin.isGranted) {
    lapor(
      'Izin Bluetooth ditolak. Aktifkan "Perangkat di sekitar" di Info Aplikasi.',
    );
    if (izin.isPermanentlyDenied) await openAppSettings();
    return false;
  }
  final nyala = await PrintBluetoothThermal.bluetoothEnabled.timeout(
    const Duration(seconds: 5),
    onTimeout: () => false,
  );
  if (!nyala) {
    lapor('Bluetooth HP masih mati. Nyalakan dulu.');
    return false;
  }
  return true;
}
