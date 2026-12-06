import 'package:flutter_test/flutter_test.dart';
import 'package:ps_mobileapp_main/utils/offline_sale_allocation.dart';

RackStock rack(String id, String type, int pieces) =>
    RackStock(id: id, code: id, name: id, type: type, pieces: pieces);

List<List<Object>> plan(int qty, List<RackStock> racks) =>
    suggestAllocations(qty, racks).map((a) => [a.rackId, a.amount]).toList();

void main() {
  final racks = [
    rack('B1', 'BESAR', 30), // 2 lusin
    rack('B2', 'BESAR', 120), // 10 lusin
    rack('K1', 'KECIL', 3),
    rack('K2', 'KECIL', 8),
  ];

  test('lusin utuh dari gudang besar, sisa dari gudang kecil', () {
    expect(plan(14, racks), [['B1', 1], ['K1', 2]]);
    expect(plan(24, racks), [['B1', 2]]);
    expect(plan(12, racks), [['B1', 1]]);
  });

  test('kurang dari 12 pcs ke gudang kecil dengan rak paling pas', () {
    expect(plan(5, racks), [['K2', 5]]);
    expect(plan(3, racks), [['K1', 3]]);
  });

  test('beberapa rak kalau satu tidak cukup', () {
    expect(plan(10, racks), [['K2', 8], ['K1', 2]]);
    expect(plan(36, racks), [['B2', 3]]);
  });

  test('yang tidak tertutup dibiarkan kurang untuk diisi user', () {
    final onlyBig = racks.where((r) => r.big).toList();
    final a = suggestAllocations(7, onlyBig);
    expect(a, isEmpty);
    expect(shortage(7, a, onlyBig), 7);

    final onlySmall = racks.where((r) => !r.big).toList();
    final b = suggestAllocations(30, onlySmall);
    expect(shortage(30, b, onlySmall), 19);
    expect(suggestAllocations(0, racks), isEmpty);
  });

  test('lusin yang tidak ada di gudang besar jatuh ke gudang kecil', () {
    final r = [rack('K', 'KECIL', 40)];
    expect(plan(26, r), [['K', 26]]);
  });

  test('pindah rak mengubah satuan dengan jumlah pcs yang sama', () {
    final b = rack('B', 'BESAR', 60);
    final k = rack('K', 'KECIL', 40);
    expect(convertAmount(Allocation('x', 'B', 2), b, k), 24);
    expect(convertAmount(Allocation('x', 'K', 24), k, b), 2);
    expect(convertAmount(Allocation('x', 'K', 5), k, b), 1);
  });
}
