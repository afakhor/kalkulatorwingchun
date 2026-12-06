// nota_hash.dart — LOGIKA PENGAMAN FAKTUR (garam acak + cek hash + verifikasi)
// File BARU. Tidak mengubah file lain. Dipakai nota_pdf.dart + nota_preview.dart.
//
// CARA KERJA:
// 1. Tiap faktur dibuat -> acakGaram() mengacak 4 karakter baru (garam).
// 2. cek = 4 karakter pertama HMAC(kunci, garam + seluruh isi faktur).
// 3. Nomor tercetak = 'B.W - 000001B.I-GARAM-CEK', contoh 'B.W - 000001B.I-M9EP-8030'.
// 4. Verifikasi: baca garam + cek dari nomor tercetak -> hitung ulang dari isi
//    faktur -> bandingkan. Sama = asli, beda = sudah diubah.
// PENTING: garam harus DISIMPAN di PoOrder (field kodeAcak) supaya nomor faktur
// TIDAK berubah tiap kali PDF dibuat ulang. Lihat po_models.dart di bawah.

import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import '../../core/formatter.dart';
import '../calculator/po_calculator.dart';
import '../po/po_models.dart';

// KUNCI RAHASIA — hanya ada di aplikasi, JANGAN pernah dicetak di faktur.
// Ganti dengan kunci punyamu sendiri yang panjang. Siapa pun yang tahu kunci
// ini bisa menghitung cek palsu, jadi jangan dibagikan.
const _kunciRahasia = 'ganti-dengan-kunci-rahasia-panjang-milik-toko';

// Acak garam 4 karakter. Huruf yang mudah salah baca dibuang:
// tanpa 0/O (nol/huruf O) dan tanpa 1/I/L (satu/huruf I/huruf L).
String acakGaram() {
  const huruf = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  final r = Random.secure();
  return List.generate(4, (_) => huruf[r.nextInt(huruf.length)]).join();
}

// Rangkaian barang untuk hash. Pakai nilai MENTAH (bukan teks tercetak),
// supaya PDF dan Preview menghitung nilai yang persis sama.
String _barangUntukHash(PoOrder po) {
  return po.items.map((i) {
    final sub = i.qty * i.hargaSatuan - i.diskonItem;
    return '${i.namaBarang}|${i.qty}|${i.satuan}|${i.hargaSatuan}|$sub';
  }).join(';');
}

// Hitung 4 karakter cek dari garam + SELURUH isi faktur yang tercetak.
// Yang masuk hitungan = yang tercetak di faktur: KOP, nomor, total, nama,
// telp, tanggal, barang, catatan. Catatan dipakai mentah (po.catatan), karena
// teks pengganti kalau catatan kosong beda antara PDF dan Preview.
String hitungCek({
  required String garam,
  required String namaToko,
  required PoOrder po,
}) {
  final h = hitungPO(po);
  final telp = po.customer.nomorWA.trim();
  final data =
      '$garam|$namaToko|${po.id}|${h.totalAkhir}|${po.customer.namaOrang}|$telp|${formatTanggal(po.tanggal)}|${_barangUntukHash(po)}|${po.catatan}';
  final hmac = Hmac(sha256, utf8.encode(_kunciRahasia));
  return hmac.convert(utf8.encode(data)).toString().substring(0, 4).toUpperCase();
}

// Nomor faktur lengkap yang tercetak: 'B.W - 000001B.I-GARAM-CEK'.
String nomorAman(PoOrder po, String garam, String namaToko) {
  return '${po.id}-$garam-${hitungCek(garam: garam, namaToko: namaToko, po: po)}';
}

// Baca garam + cek dari nomor tercetak. Null kalau formatnya bukan nomor aman.
({String garam, String cek})? parseNomor(String nomor) {
  final m = RegExp(r'-([A-Z2-9]{4})-([A-Z2-9]{4})\s*$').firstMatch(nomor.trim());
  if (m == null) return null;
  return (garam: m.group(1)!, cek: m.group(2)!);
}

// Verifikasi: apakah nomor tercetak ini cocok dengan isi PO ini?
// Dipakai saat memeriksa faktur: kalau false -> tampilkan papan blokir.
bool verifikasiNomor({
  required PoOrder po,
  required String nomorTercetak,
  required String namaToko,
}) {
  final parsed = parseNomor(nomorTercetak);
  if (parsed == null) return false;
  final cekUlang = hitungCek(garam: parsed.garam, namaToko: namaToko, po: po);
  return cekUlang == parsed.cek;
}
