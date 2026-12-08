import 'package:freezed_annotation/freezed_annotation.dart';

part 'po_models.freezed.dart';
part 'po_models.g.dart';

@freezed
abstract class Customer with _$Customer {
  const factory Customer({
    required String id,
    required String namaOrang,
    required String nomorWA,
    @Default('') String alamat,
  }) = _Customer;

  factory Customer.fromJson(Map<String, dynamic> j) => _$CustomerFromJson(j);
}

@freezed
abstract class PoItem with _$PoItem {
  const factory PoItem({
    required String namaBarang,
    @Default(1) int qty,
    @Default(0) int hargaSatuan,
    @Default(0) int diskonItem,
    @Default('') String kodeBarang,
    @Default('') String variasi,
    @Default('pcs') String satuan,
    // Keterangan step (contoh "12.500 x 14 x 6"), diisi otomatis dari
    // rantai hitungan baris PO. TIDAK ikut segel (lihat nota_hash.dart).
    @Default('') String keterangan,
  }) = _PoItem;

  factory PoItem.fromJson(Map<String, dynamic> j) => _$PoItemFromJson(j);
}

enum PoStatus { draft, dikirim, dikonfirmasi, lunas, batal }

@freezed
abstract class PoOrder with _$PoOrder {
  const factory PoOrder({
    required String id,
    required Customer customer,
    @Default([]) List<PoItem> items,
    required DateTime tanggal,
    @Default(0) int ongkir,
    @Default(0) int diskonTotal,
    @Default(0) int dp,
    @Default(PoStatus.draft) PoStatus status,
    @Default('') String catatan,
    // GARAM ACAK pengaman faktur: diacak sekali saat PO dibuat (kodeAcak: acakGaram()).
    // Disimpan di sini supaya nomor faktur 'B.W - 000001B.I-GARAM-CEK' TIDAK berubah
    // tiap kali PDF dibuat ulang. Default '' = PO lama yang belum diamankan;
    // Preview akan mengisinya sekali lewat onChanged (lihat nota_preview.dart).
    @Default('') String kodeAcak,
    // SEGEL: cek yang disimpan saat PO dibuat/disimpan (lihat nota_hash.dart).
    // Preview/PDF membandingkan segel ini dengan hitungan ulang dari isi.
    // Cocok = ASLI, tidak cocok = SUDAH DIUBAH -> watermark + papan merah.
    @Default('') String segel,
  }) = _PoOrder;

  factory PoOrder.fromJson(Map<String, dynamic> j) => _$PoOrderFromJson(j);
}
