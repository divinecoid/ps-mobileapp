/// Pembagian jumlah barang ke rak untuk Penjualan Offline.
///
/// Gudang besar dihitung per lusin (12 pcs), gudang kecil per pcs.
library;

const dozenQty = 12;

/// Rak yang menyimpan satu barang, beserta stoknya dalam pcs.
class RackStock {
  final String id, code, name, type;
  final int pieces;

  const RackStock({
    required this.id,
    required this.code,
    required this.name,
    required this.type,
    required this.pieces,
  });

  factory RackStock.fromJson(Map<String, dynamic> j) => RackStock(
        id: j['rack_id'] as String,
        code: '${j['code'] ?? ''}',
        name: '${j['name'] ?? ''}',
        type: j['type'] as String,
        pieces: (j['pieces'] as num).toInt(),
      );

  bool get big => type == 'BESAR';

  /// Yang masih bisa diambil dari rak ini, dalam satuannya (lusin / pcs).
  int get capacity => big ? pieces ~/ dozenQty : pieces;
}

/// Sebagian dari satu barang yang diambil dari satu rak: lusin (rak besar) atau pcs (rak kecil).
class Allocation {
  final String id;
  String rackId;
  int amount;

  /// Barcode satuan yang sudah di-scan (rak kecil).
  final List<String> scans = [];

  Allocation(this.id, this.rackId, this.amount);
}

int _seq = 0;
String _newId() => 'a${_seq++}';

List<MapEntry<RackStock, int>> _fill(int needed, List<RackStock> racks) {
  if (needed <= 0) return [];
  final usable = racks.where((r) => r.capacity > 0).toList();

  // Satu rak yang cukup untuk semuanya: pilih yang paling pas.
  final fits = usable.where((r) => r.capacity >= needed).toList()
    ..sort((a, b) => a.capacity.compareTo(b.capacity));
  if (fits.isNotEmpty) return [MapEntry(fits.first, needed)];

  // Kalau tidak ada, ambil dari rak terbesar dulu.
  usable.sort((a, b) => b.capacity.compareTo(a.capacity));
  final out = <MapEntry<RackStock, int>>[];
  var left = needed;
  for (final r in usable) {
    if (left <= 0) break;
    final take = r.capacity < left ? r.capacity : left;
    out.add(MapEntry(r, take));
    left -= take;
  }
  return out;
}

/// Saran awal untuk [qty] pcs: lusin utuh dari gudang besar, sisanya (kurang
/// dari 12) dari gudang kecil. Lusin yang tidak tertutup gudang besar jatuh ke
/// gudang kecil. Yang masih kurang dibiarkan untuk diisi user.
List<Allocation> suggestAllocations(int qty, List<RackStock> racks) {
  if (qty < 1) return [];
  final big = _fill(qty ~/ dozenQty, racks.where((r) => r.big).toList());
  final bigDozens = big.fold<int>(0, (a, e) => a + e.value);
  final small =
      _fill(qty - bigDozens * dozenQty, racks.where((r) => !r.big).toList());
  return [...big, ...small]
      .map((e) => Allocation(_newId(), e.key.id, e.value))
      .toList();
}

int piecesOf(Allocation a, RackStock? rack) =>
    rack != null && rack.big ? a.amount * dozenQty : a.amount;

/// Pcs yang masih kurang (positif) atau berlebih (negatif) dari [qty].
int shortage(int qty, List<Allocation> allocs, List<RackStock> racks) {
  var got = 0;
  for (final a in allocs) {
    got += piecesOf(a, racks.where((r) => r.id == a.rackId).firstOrNull);
  }
  return qty - got;
}

/// Pindah rak mempertahankan jumlah pcs sebisa mungkin.
int convertAmount(Allocation a, RackStock? from, RackStock? to) {
  if (to == null) return a.amount;
  if (from == null || from.big == to.big) {
    final capped = a.amount < to.capacity ? a.amount : to.capacity;
    return capped > 0 ? capped : a.amount;
  }
  final pieces = piecesOf(a, from);
  final amount = to.big ? (pieces ~/ dozenQty).clamp(1, 1 << 30) : pieces;
  final capped = amount < to.capacity ? amount : to.capacity;
  return capped > 0 ? capped : amount;
}
