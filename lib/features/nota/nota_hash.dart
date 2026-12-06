// nota_hash.dart — SEGEL FAKTUR (kunci + garam + cek)
// Cara kerja:
//  - Saat PO dibuat/disimpan lewat aplikasi -> segel dihitung dari isi PO, disimpan di po.segel.
//  - Saat Preview/PDF dibuka -> segel dihitung ulang dari isi yang tampil,
//    dibandingkan dengan po.segel. Cocok = ASLI. Tidak cocok = SUDAH DIUBAH.
//  - Nomor yang tercetak = id PO + garam + cek, contoh: B.W - 000001B.I-M9EP-8030
//  - KOP (nama toko) ikut masuk hitungan segel, jadi ganti KOP = segel berubah.
//
// PENTING: tanda tangan fungsi di sini HARUS sama dengan pemanggilnya:
//   nota_pdf.dart     -> nomorAman(po, garam, namaToko)
//   nota_preview.dart -> nomorAman(po, _garam, widget.namaToko)
//   home_daftar_po    -> segelUntuk(po) / segelUntuk(po, namaToko)

import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import '../po/po_models.dart';

/// GANTI dengan kunci rahasia panjang milik toko. Jangan dibagikan.
/// Kunci ini yang membuat orang lain tidak bisa membuat segel palsu
/// walaupun mereka tahu rumusnya.
/// WAJIB DIGANTI sebelum dipakai jualan — selama masih placeholder di
/// bawah, segelnya bisa dipalsukan siapa saja yang membaca file ini.
const String kunciRahasiaToko = 'ganti-dengan-kunci-rahasia-panjang-milik-toko';

/// Garam 4 karakter, diacak sekali per PO. Contoh: M9EP
String acakGaram() {
  const huruf = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final acak = Random.secure();
  return List.generate(4, (_) => huruf[acak.nextInt(huruf.length)]).join();
}

/// Isi yang ikut dihitung segelnya. Kalau 1 huruf saja berubah -> cek berubah.
/// Field diambil dari PoOrder ASLI: customer object + PoItem (namaBarang/qty/hargaSatuan).
/// Yang SENGAJA tidak ikut: segel (supaya tidak melingkar) dan status
/// (ganti draft -> lunas tidak boleh membuat faktur jadi merah).
String _isiUntukSegel(PoOrder po, String namaToko) {
  final barang = po.items
      .map((e) => '${e.namaBarang}|${e.qty}|${e.hargaSatuan}|${e.satuan}|${e.variasi}|${e.diskonItem}')
      .join(';');
  return '${po.kodeAcak}|$namaToko|${po.id}|${po.tanggal.toIso8601String()}|'
      '${po.customer.namaOrang}|${po.customer.nomorWA}|${po.customer.alamat}|'
      '$barang|${po.diskonTotal}|${po.ongkir}|${po.dp}|${po.catatan}';
}

/// Cek 4 karakter dari isi PO + garam + kunci. Contoh: 8030
String hitungCek(PoOrder po, [String namaToko = 'BASKORO WINGCHUN']) {
  final hmac = Hmac(sha256, utf8.encode(kunciRahasiaToko));
  final hasil = hmac.convert(utf8.encode(_isiUntukSegel(po, namaToko)));
  return hasil.toString().substring(0, 4).toUpperCase();
}

/// Segel yang disimpan di po.segel saat PO dibuat/disimpan.
String segelUntuk(PoOrder po, [String namaToko = 'BASKORO WINGCHUN']) =>
    hitungCek(po, namaToko);

/// Nomor aman yang tercetak di faktur: id + garam + cek.
/// Cek dihitung dengan garam yang DICETAK (bukan po.kodeAcak), supaya
/// nomor selalu valid walaupun garam diteruskan dari Preview.
String nomorAman(PoOrder po, String garam, [String namaToko = 'BASKORO WINGCHUN']) {
  final poCetak = garam == po.kodeAcak ? po : po.copyWith(kodeAcak: garam);
  return '${po.id}-$garam-${hitungCek(poCetak, namaToko)}';
}

/// true = isi masih sama dengan saat disegel (ASLI).
/// false = isi sudah berubah tanpa lewat simpan aplikasi (SUDAH DIUBAH).
/// Segel kosong (PO lama sebelum fitur ini) dianggap masih asli,
/// supaya faktur lamamu tidak tiba-tiba tertutup papan merah.
bool segelCocok(PoOrder po, [String namaToko = 'BASKORO WINGCHUN']) =>
    po.segel.isEmpty || po.segel == segelUntuk(po, namaToko);

/// Verifikasi dari nomor tercetak: garam di nomor harus sama dengan
/// garam PO, dan cek di nomor harus sama dengan cek isi PO saat ini.
/// FIX: nomor dibaca dari BELAKANG (2 bagian terakhir = garam + cek),
/// karena id PO sendiri mengandung '-' ('B.W - 000001B.I'), jadi
/// split('-') lalu ambil bagian[1] akan salah baca garamnya.
bool verifikasiNomor(String nomor, PoOrder po, [String namaToko = 'BASKORO WINGCHUN']) {
  final bagian = nomor.split('-');
  if (bagian.length < 3) return false;
  final garamCetak = bagian[bagian.length - 2];
  if (po.kodeAcak.isNotEmpty && garamCetak != po.kodeAcak) return false;
  final poCetak = garamCetak == po.kodeAcak ? po : po.copyWith(kodeAcak: garamCetak);
  return bagian.last == hitungCek(poCetak, namaToko);
}
