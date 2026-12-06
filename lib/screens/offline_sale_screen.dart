import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../components/app_drawer.dart';
import '../components/toast.dart';
import '../utils/navigation_helper.dart';
import '../utils/offline_sale_allocation.dart';
import '../utils/sound_service.dart';
import '../api/offline_sale_service.dart';
import 'offline_sale_history_screen.dart';

/// Satu barang yang diminta pelanggan: jumlah, rak asalnya, dan scan rak kecil.
class _Pick {
  final String modelId, colorId, sizeId, label;
  final int bigPieces, smallPieces;
  final List<RackStock> racks;
  List<Allocation> allocs = [];
  int qty = 0;
  final TextEditingController qtyCtl = TextEditingController();

  _Pick({
    required this.modelId,
    required this.colorId,
    required this.sizeId,
    required this.label,
    required this.bigPieces,
    required this.smallPieces,
    required this.racks,
  });

  String get key => '$modelId|$colorId|$sizeId';

  RackStock? rack(String id) => racks.where((r) => r.id == id).firstOrNull;

  int get diff => shortage(qty, allocs, racks);
}

class OfflineSaleScreen extends StatefulWidget {
  const OfflineSaleScreen({super.key});

  @override
  State<OfflineSaleScreen> createState() => _OfflineSaleScreenState();
}

class _OfflineSaleScreenState extends State<OfflineSaleScreen> {
  final List<_Pick> _picks = [];
  final Map<String, TextEditingController> _amountCtl = {};
  bool _busy = false;
  bool _submitting = false;

  @override
  void dispose() {
    for (final p in _picks) {
      p.qtyCtl.dispose();
    }
    for (final c in _amountCtl.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctl(Allocation a) =>
      _amountCtl.putIfAbsent(a.id, () => TextEditingController(text: '${a.amount}'));

  void _setAmount(Allocation a, int value) {
    a.amount = value;
    final c = _ctl(a);
    if (c.text != '$value') c.text = '$value';
  }

  int get _dozenTotal {
    var n = 0;
    for (final p in _picks) {
      for (final a in p.allocs) {
        if (p.rack(a.rackId)?.big == true) n += a.amount;
      }
    }
    return n;
  }

  int get _pieceTotal {
    var n = 0;
    for (final p in _picks) {
      for (final a in p.allocs) {
        if (p.rack(a.rackId)?.big == false) n += a.amount;
      }
    }
    return n;
  }

  /// Semua yang masih menahan submit, dalam kalimat biasa.
  List<String> get _problems {
    final out = <String>[];
    for (final p in _picks) {
      if (p.qty < 1) {
        out.add('${p.label}: isi jumlah.');
        continue;
      }
      if (p.diff > 0) out.add('${p.label}: kurang ${p.diff} pcs, tambahkan rak.');
      if (p.diff < 0) out.add('${p.label}: lebih ${-p.diff} pcs dari jumlah.');
      for (final a in p.allocs) {
        final r = p.rack(a.rackId);
        if (r == null || a.amount < 1 || a.amount > r.capacity) {
          out.add('${p.label}: jumlah di rak ${r?.name ?? '-'} tidak valid.');
        } else if (!r.big && a.scans.length < a.amount) {
          out.add(
              '${p.label}: scan ${a.scans.length}/${a.amount} pcs di rak ${r.name}.');
        }
      }
    }
    return out;
  }

  void _fail(String message) {
    SoundService().playError();
    Toast.show(context, '❌ $message', isError: true);
  }

  Future<void> _addItem() async {
    final item = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ItemPicker(
        taken: _picks.map((p) => p.key).toSet(),
      ),
    );
    if (item == null || !mounted) return;

    setState(() => _busy = true);
    final res = await OfflineSaleService.racks(
        item['model_id'], item['color_id'], item['size_id']);
    if (!mounted) return;
    setState(() => _busy = false);
    if (res['success'] != true) return _fail('${res['message']}');

    setState(() => _picks.add(_Pick(
          modelId: item['model_id'],
          colorId: item['color_id'],
          sizeId: item['size_id'],
          label: '${item['label']}',
          bigPieces: (item['big_pieces'] as num).toInt(),
          smallPieces: (item['small_pieces'] as num).toInt(),
          racks: (res['data'] as List)
              .map((r) => RackStock.fromJson(Map<String, dynamic>.from(r)))
              .toList(),
        )));
  }

  /// Jumlah baru = saran baru; scan di rak yang masih dipakai dipertahankan.
  void _setQty(_Pick p, String text) {
    final qty = int.tryParse(text.trim()) ?? 0;
    final pool = <String, List<String>>{
      for (final a in p.allocs) a.rackId: [...a.scans]
    };
    final allocs = suggestAllocations(qty, p.racks);
    for (final a in allocs) {
      if (p.rack(a.rackId)?.big == false) {
        a.scans.addAll((pool[a.rackId] ?? []).take(a.amount));
      }
    }
    setState(() {
      p.qty = qty;
      p.allocs = allocs;
    });
  }

  void _setRack(_Pick p, Allocation a, String rackId) {
    final amount = convertAmount(a, p.rack(a.rackId), p.rack(rackId));
    setState(() {
      a.rackId = rackId;
      a.scans.clear();
      _setAmount(a, amount);
    });
  }

  void _typeAmount(_Pick p, Allocation a, String text) {
    final r = p.rack(a.rackId);
    if (r == null) return;
    var v = int.tryParse(text.trim()) ?? 0;
    if (v > r.capacity) v = r.capacity;
    if (v < 0) v = 0;
    setState(() {
      a.amount = v;
      if (!r.big && a.scans.length > v) a.scans.removeRange(v, a.scans.length);
    });
    if (text.trim().isNotEmpty && text.trim() != '$v') _ctl(a).text = '$v';
  }

  void _addAlloc(_Pick p) {
    final free =
        p.racks.where((r) => !p.allocs.any((a) => a.rackId == r.id)).firstOrNull;
    if (free == null) return;
    final d = p.diff;
    final want = free.big ? d ~/ dozenQty : d;
    final amount = want.clamp(1, free.capacity < 1 ? 1 : free.capacity);
    setState(() => p.allocs.add(Allocation('m${DateTime.now().microsecondsSinceEpoch}', free.id, amount)));
  }

  /// Scan satu barcode satuan untuk satu rak kecil. Mengembalikan pesan salah, atau null kalau berhasil.
  Future<String?> _scanPiece(_Pick p, Allocation a, String raw) async {
    final code = raw.trim();
    if (code.isEmpty) return 'Kosong';
    if (!code.contains('|')) return 'Scan QR barang satuan (bukan QR rak).';
    if (_picks.any((x) => x.allocs.any((al) => al.scans.contains(code)))) {
      return 'Barcode sudah di-scan!';
    }
    final res = await OfflineSaleService.validateBarcode(code, a.rackId);
    if (res['success'] != true) return '${res['message']}';
    final d = res['data'];
    if (d['type'] != 'PIECE') {
      return 'Barcode lusinan tidak perlu di-scan; isi jumlah lusin.';
    }
    if ('${d['model_id']}|${d['color_id']}|${d['size_id']}' != p.key) {
      return 'Barang ini ${d['model'] ?? ''} ${d['color'] ?? ''} ${d['size'] ?? ''}, bukan ${p.label}.';
    }
    if (mounted) setState(() => a.scans.add(code));
    return null;
  }

  Future<void> _openScan(_Pick p, Allocation a) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _ScanPage(
          title: p.label,
          rackName: p.rack(a.rackId)?.name ?? '-',
          scanned: () => a.scans.length,
          target: () => a.amount,
          onCode: (code) => _scanPiece(p, a, code),
        ),
      ),
    );
  }

  Future<bool> _confirm(String title, String message, String action) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action, style: const TextStyle(color: Colors.red))),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _reset() async {
    if (await _confirm('Reset daftar?',
            'Semua barang di daftar penjualan akan dihapus.', 'Reset') &&
        mounted) {
      setState(_clearPicks);
    }
  }

  void _clearPicks() {
    // Controller tetap hidup sampai layar ditutup; dilepas di dispose().
    _picks.clear();
  }

  Future<bool> _confirmLeave(String what) async {
    if (_picks.isEmpty) return true;
    return _confirm('Peringatan',
        'Ada ${_picks.length} barang yang belum di-submit.\n\nYakin ingin $what?',
        'Ya');
  }

  Future<void> _handleMenuSelection(BuildContext context, String menu) async {
    if (await _confirmLeave('pindah menu') && context.mounted) {
      NavigationHelper.handleMenuSelection(context, menu,
          currentScreen: 'offline_sale');
    }
  }

  List<Map<String, dynamic>> _submitItems() {
    final items = <Map<String, dynamic>>[];
    for (final p in _picks) {
      final ids = {
        'model_id': p.modelId,
        'color_id': p.colorId,
        'size_id': p.sizeId
      };
      for (final a in p.allocs) {
        if (p.rack(a.rackId)?.big == true) {
          items.add({'rack_id': a.rackId, 'dozens': a.amount, ...ids});
        } else {
          for (final code in a.scans) {
            items.add({'rack_id': a.rackId, 'barcode': code, ...ids});
          }
        }
      }
    }
    return items;
  }

  Future<void> _openSubmitSheet() async {
    final problems = _problems;
    if (_picks.isEmpty) {
      Toast.show(context, '⚠️ Tambahkan minimal 1 barang terlebih dahulu!',
          isError: true);
      return;
    }
    if (problems.isNotEmpty) return _fail(problems.first);
    final result = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _SubmitSheet(
        summary:
            '$_dozenTotal lusin (${_dozenTotal * dozenQty} pcs) dari gudang besar dan $_pieceTotal pcs dari gudang kecil akan langsung dikurangi dari stok.',
      ),
    );
    if (result != null && mounted) await _submit(result[0], result[1]);
  }

  Future<void> _submit(String customerName, String notes) async {
    setState(() => _submitting = true);
    try {
      final result = await OfflineSaleService.submit(
        items: _submitItems(),
        customerName: customerName,
        notes: notes,
      );
      if (!mounted) return;
      final ok = result['success'] == true;
      if (ok) {
        SoundService().playSuccess();
        setState(_clearPicks);
      } else {
        SoundService().playError();
      }
      await showDialog(
        context: context,
        barrierDismissible: !ok,
        builder: (ctx) => AlertDialog(
          title: Text(ok ? 'Berhasil' : 'Gagal'),
          content: Text('${result['message']}'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('OK'))
          ],
        ),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final problems = _problems;
    return PopScope(
      canPop: _picks.isEmpty,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (await _confirmLeave('keluar') && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.blue.shade700,
          leading: Builder(
            builder: (context) => IconButton(
              icon: const Icon(Icons.menu, color: Colors.white),
              onPressed: () => Scaffold.of(context).openDrawer(),
            ),
          ),
          title: const Text('PENJUALAN OFFLINE',
              style:
                  TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          centerTitle: true,
          actions: [
            IconButton(
              icon: const Icon(Icons.history, color: Colors.white),
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const OfflineSaleHistoryScreen())),
            ),
            if (_picks.isNotEmpty)
              IconButton(
                  icon: const Icon(Icons.delete_sweep, color: Colors.white),
                  onPressed: _reset),
          ],
        ),
        drawer: AppDrawer(
            onMenuSelected: (menu) => _handleMenuSelection(context, menu)),
        body: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _busy || _submitting ? null : _addItem,
                      icon: const Icon(Icons.search),
                      label: const Text('Cari & tambah barang'),
                      style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_picks.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                          'Pilih barang yang dicari pelanggan, isi jumlah (pcs). Kelipatan 12 disarankan dari gudang besar, sisanya dari gudang kecil (scan QR barang). Rak bisa diganti.',
                          style: TextStyle(color: Colors.grey)),
                    ),
                  for (final p in _picks) _pickCard(p),
                ],
              ),
            ),
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_picks.isNotEmpty)
                    Text(
                        '$_dozenTotal lusin (${_dozenTotal * dozenQty} pcs) gudang besar • $_pieceTotal pcs gudang kecil',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  if (problems.isNotEmpty)
                    Text(problems.take(2).join('\n'),
                        style: const TextStyle(color: Colors.red, fontSize: 12)),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _submitting || _picks.isEmpty || problems.isNotEmpty
                          ? null
                          : _openSubmitSheet,
                      icon: _submitting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.send),
                      label: Text(
                          _submitting ? 'Memproses...' : 'Submit Penjualan'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue.shade700,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pickCard(_Pick p) {
    final diff = p.diff;
    return Card(
      key: ValueKey(p.key),
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                  child: Text(p.label,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.bold))),
              IconButton(
                  icon: const Icon(Icons.delete, color: Colors.red),
                  onPressed: () => setState(() => _picks.remove(p))),
            ]),
            Text('Stok: besar ${p.bigPieces} pcs • kecil ${p.smallPieces} pcs',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
            const SizedBox(height: 8),
            Row(children: [
              SizedBox(
                width: 110,
                child: TextField(
                  controller: p.qtyCtl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: 'Jumlah (pcs)',
                      isDense: true,
                      border: OutlineInputBorder()),
                  onChanged: (v) => _setQty(p, v),
                ),
              ),
              const SizedBox(width: 12),
              if (p.qty > 0)
                Expanded(
                  child: Text(
                      diff == 0
                          ? 'Jumlah terpenuhi'
                          : diff > 0
                              ? 'Kurang $diff pcs'
                              : 'Lebih ${-diff} pcs',
                      style: TextStyle(
                          color: diff == 0 ? Colors.green : Colors.red,
                          fontWeight: FontWeight.w600)),
                ),
            ]),
            if (p.qty > 0) ...[
              const SizedBox(height: 8),
              for (final a in p.allocs) _allocRow(p, a),
              if (p.allocs.length < p.racks.length)
                TextButton.icon(
                    onPressed: () => _addAlloc(p),
                    icon: const Icon(Icons.add),
                    label: const Text('Tambah rak')),
            ],
          ],
        ),
      ),
    );
  }

  Widget _allocRow(_Pick p, Allocation a) {
    final r = p.rack(a.rackId);
    final big = r?.big ?? false;
    return Container(
      key: ValueKey(a.id),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
          border: Border.all(color: Colors.grey.shade300),
          borderRadius: BorderRadius.circular(8)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String>(
            initialValue: a.rackId,
            isExpanded: true,
            decoration: const InputDecoration(
                isDense: true, border: OutlineInputBorder()),
            items: [
              for (final rk in p.racks)
                DropdownMenuItem(
                  value: rk.id,
                  enabled: rk.id == a.rackId ||
                      !p.allocs.any((x) => x.rackId == rk.id),
                  child: Text(
                      '${rk.name} • ${rk.big ? 'Besar, ${rk.pieces ~/ dozenQty} lusin (${rk.pieces} pcs)' : 'Kecil, ${rk.pieces} pcs'}',
                      overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) {
              if (v != null && v != a.rackId) _setRack(p, a, v);
            },
          ),
          const SizedBox(height: 8),
          Row(children: [
            SizedBox(
              width: 80,
              child: TextField(
                controller: _ctl(a),
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    isDense: true, border: OutlineInputBorder()),
                onChanged: (v) => _typeAmount(p, a, v),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
                child: Text(big ? 'lusin (${a.amount * dozenQty} pcs)' : 'pcs')),
            IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => p.allocs.remove(a))),
          ]),
          if (big)
            Text('Gudang besar: stok dikurangi sesuai jumlah lusin, tanpa scan.',
                style: TextStyle(fontSize: 11, color: Colors.grey.shade600))
          else ...[
            Row(children: [
              Text('Scan ${a.scans.length}/${a.amount}',
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: a.scans.length >= a.amount
                          ? Colors.green
                          : Colors.orange.shade800)),
              const Spacer(),
              if (a.scans.length < a.amount)
                OutlinedButton.icon(
                    onPressed: () => _openScan(p, a),
                    icon: const Icon(Icons.qr_code_scanner, size: 18),
                    label: const Text('Scan')),
            ]),
            if (a.scans.isNotEmpty)
              Wrap(spacing: 4, children: [
                for (final code in a.scans)
                  InputChip(
                    label: Text(code.split('|').last,
                        style: const TextStyle(fontSize: 11)),
                    visualDensity: VisualDensity.compact,
                    onDeleted: () => setState(() => a.scans.remove(code)),
                  ),
              ]),
          ],
        ],
      ),
    );
  }
}

/// Pencarian barang berstok; pops item terpilih atau null.
class _ItemPicker extends StatefulWidget {
  final Set<String> taken;
  const _ItemPicker({required this.taken});

  @override
  State<_ItemPicker> createState() => _ItemPickerState();
}

class _ItemPickerState extends State<_ItemPicker> {
  static const _fields = ['model_id', 'color_id', 'size_id'];
  static const _labels = {
    'model_id': 'Model',
    'color_id': 'Warna',
    'size_id': 'Size'
  };
  static const _facetKeys = {
    'model_id': 'models',
    'color_id': 'colors',
    'size_id': 'sizes'
  };

  final _search = TextEditingController();
  Timer? _debounce;
  final Map<String, String> _filters = {};
  Map<String, List<Map<String, dynamic>>> _facets = {};
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  bool get _hasFilter => _search.text.trim().isNotEmpty || _filters.isNotEmpty;

  Future<void> _load() async {
    final results = await Future.wait([
      OfflineSaleService.items(_search.text, _filters),
      OfflineSaleService.itemFilters(_filters),
    ]);
    if (!mounted) return;
    final res = results[0];
    final facets = results[1];
    setState(() {
      _loading = false;
      _error = res['success'] == true ? null : '${res['message']}';
      if (res['success'] == true) {
        _items = (res['data'] as List)
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      if (facets['success'] == true) {
        final data = Map<String, dynamic>.from(facets['data']);
        _facets = {
          for (final f in _fields)
            f: (data[_facetKeys[f]] as List? ?? [])
                .map((e) => Map<String, dynamic>.from(e))
                .toList(),
        };
      }
    });
  }

  void _setFilter(String field, String? value) {
    setState(() {
      if (value == null || value.isEmpty) {
        _filters.remove(field);
      } else {
        _filters[field] = value;
      }
    });
    _load();
  }

  void _reset() {
    _search.clear();
    setState(_filters.clear);
    _load();
  }

  Widget _filterBox(String field) {
    final options = _facets[field] ?? [];
    final current = _filters[field];
    return DropdownButtonFormField<String>(
      // Kunci berubah saat filter di-reset supaya pilihan tampil kembali kosong.
      key: ValueKey('$field-${current ?? ''}'),
      initialValue: options.any((o) => o['id'] == current) ? current : null,
      isExpanded: true,
      decoration: InputDecoration(
          labelText: _labels[field],
          isDense: true,
          border: const OutlineInputBorder()),
      items: [
        DropdownMenuItem<String>(
            value: '', child: Text('Semua ${_labels[field]}')),
        for (final o in options)
          DropdownMenuItem<String>(
              value: '${o['id']}',
              child: Text('${o['name'] ?? '-'}', overflow: TextOverflow.ellipsis)),
      ],
      onChanged: (v) => _setFilter(field, v),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(
          children: [
            TextField(
              controller: _search,
              decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Ketik model, warna, atau size',
                  isDense: true,
                  border: OutlineInputBorder()),
              onChanged: (_) {
                setState(() {});
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 300), _load);
              },
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: _filterBox('model_id')),
              IconButton(
                tooltip: 'Reset filter',
                onPressed: _hasFilter ? _reset : null,
                icon: const Icon(Icons.filter_alt_off),
              ),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: _filterBox('color_id')),
              const SizedBox(width: 8),
              Expanded(child: _filterBox('size_id')),
            ]),
            const SizedBox(height: 8),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(child: Text(_error!))
                      : _items.isEmpty
                          ? const Center(
                              child: Text('Tidak ada barang berstok yang cocok.'))
                          : ListView.separated(
                              itemCount: _items.length,
                              separatorBuilder: (_, __) => const Divider(height: 1),
                              itemBuilder: (_, i) {
                                final it = _items[i];
                                final key =
                                    '${it['model_id']}|${it['color_id']}|${it['size_id']}';
                                final taken = widget.taken.contains(key);
                                return ListTile(
                                  dense: true,
                                  enabled: !taken,
                                  title: Text('${it['label']}'),
                                  subtitle: Text(
                                      'Besar ${it['big_pieces']} pcs • Kecil ${it['small_pieces']} pcs'),
                                  trailing: taken
                                      ? const Icon(Icons.check, color: Colors.green)
                                      : null,
                                  onTap: taken
                                      ? null
                                      : () => Navigator.pop(context, it),
                                );
                              },
                            ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Layar scan barcode satuan untuk satu rak kecil; menutup sendiri kalau jumlahnya sudah penuh.
class _ScanPage extends StatefulWidget {
  final String title, rackName;
  final int Function() scanned;
  final int Function() target;
  final Future<String?> Function(String code) onCode;

  const _ScanPage({
    required this.title,
    required this.rackName,
    required this.scanned,
    required this.target,
    required this.onCode,
  });

  @override
  State<_ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<_ScanPage> {
  final MobileScannerController _scanner =
      MobileScannerController(detectionSpeed: DetectionSpeed.normal);
  bool _busy = false;
  String _status = 'Arahkan kamera ke QR barang satuan';
  bool _error = false;

  @override
  void dispose() {
    _scanner.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_busy) return;
    final code = capture.barcodes
        .map((b) => b.rawValue)
        .whereType<String>()
        .where((c) => c.isNotEmpty)
        .firstOrNull;
    if (code == null) return;
    _busy = true;
    final error = await widget.onCode(code);
    if (!mounted) return;
    if (error != null) {
      SoundService().playError();
    } else {
      SoundService().playSuccess();
    }
    setState(() {
      _error = error != null;
      _status = error ?? '✅ ${widget.scanned()}/${widget.target()} pcs';
    });
    if (error == null && widget.scanned() >= widget.target()) {
      Navigator.pop(context);
      return;
    }
    await Future.delayed(const Duration(milliseconds: 800));
    _busy = false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.blue.shade700,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text('${widget.title}\n${widget.rackName}',
            style: const TextStyle(color: Colors.white, fontSize: 14)),
      ),
      body: Stack(children: [
        MobileScanner(
            fit: BoxFit.cover, controller: _scanner, onDetect: _onDetect),
        Center(
          child: Container(
            width: 250,
            height: 250,
            decoration: BoxDecoration(
                border: Border.all(color: Colors.white, width: 2),
                borderRadius: BorderRadius.circular(12)),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 24,
          child: Container(
            padding: const EdgeInsets.all(12),
            color: (_error ? Colors.red : Colors.black).withValues(alpha: 0.7),
            child: Text(
                '${widget.scanned()}/${widget.target()} pcs • $_status',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ),
      ]),
    );
  }
}

/// Bottom sheet konfirmasi submit; pops [customerName, notes] or null.
class _SubmitSheet extends StatefulWidget {
  final String summary;
  const _SubmitSheet({required this.summary});

  @override
  State<_SubmitSheet> createState() => _SubmitSheetState();
}

class _SubmitSheetState extends State<_SubmitSheet> {
  final _customer = TextEditingController();
  final _notes = TextEditingController();

  @override
  void dispose() {
    _customer.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Konfirmasi Penjualan Offline',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(widget.summary,
                style: TextStyle(color: Colors.grey.shade600)),
            const SizedBox(height: 12),
            TextField(
              controller: _customer,
              decoration: const InputDecoration(
                  labelText: 'Nama pelanggan (opsional)',
                  border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notes,
              maxLines: 3,
              maxLength: 1000,
              decoration: const InputDecoration(
                  labelText: 'Catatan (opsional)',
                  border: OutlineInputBorder()),
            ),
            Row(children: [
              Expanded(
                  child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Batal'))),
              const SizedBox(width: 12),
              Expanded(
                  child: ElevatedButton(
                onPressed: () => Navigator.pop(
                    context, [_customer.text.trim(), _notes.text.trim()]),
                style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue.shade700,
                    foregroundColor: Colors.white),
                child: const Text('Submit & Kurangi Stok'),
              )),
            ]),
          ],
        ),
      ),
    );
  }
}
