import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../components/app_drawer.dart';
import '../components/toast.dart';
import '../utils/navigation_helper.dart';
import '../utils/sound_service.dart';
import '../api/offline_sale_service.dart';
import 'offline_sale_history_screen.dart';

const _dozenQty = 12;

/// Satu baris penjualan: barcode yang discan, atau jumlah lusin yang diketik.
class _Line {
  final String rackId;
  final String rackName;
  final bool isDozen;
  final String? barcode;
  final String modelId, colorId, sizeId;
  final String model, color, size;
  int dozens;

  _Line({
    required this.rackId,
    required this.rackName,
    required this.isDozen,
    this.barcode,
    required this.modelId,
    required this.colorId,
    required this.sizeId,
    required this.model,
    required this.color,
    required this.size,
    this.dozens = 0,
  });

  String get combo => '$rackId|$modelId|$colorId|$sizeId';

  Map<String, dynamic> toItem() => {
        'rack_id': rackId,
        if (barcode != null)
          'barcode': barcode
        else ...{
          'dozens': dozens,
          'model_id': modelId,
          'color_id': colorId,
          'size_id': sizeId,
        },
      };
}

class OfflineSaleScreen extends StatefulWidget {
  const OfflineSaleScreen({super.key});

  @override
  State<OfflineSaleScreen> createState() => _OfflineSaleScreenState();
}

class _OfflineSaleScreenState extends State<OfflineSaleScreen> {
  final MobileScannerController _scanner =
      MobileScannerController(detectionSpeed: DetectionSpeed.normal);

  final List<_Line> _lines = [];
  Map<String, dynamic>? _rack; // id, code, name, warehouse, type
  List<Map<String, dynamic>> _rackItems = [];
  bool _busy = false;
  bool _submitting = false;

  bool get _isBig => _rack?['type'] == 'BESAR';

  @override
  void dispose() {
    _scanner.dispose();
    super.dispose();
  }

  int get _dozenTotal =>
      _lines.where((l) => l.isDozen).fold(0, (a, l) => a + l.dozens);
  int get _pieceTotal => _lines.where((l) => !l.isDozen).length;

  void _onDetect(BarcodeCapture capture) {
    for (final b in capture.barcodes) {
      final code = b.rawValue;
      if (code != null && code.isNotEmpty) {
        _handleScanned(code);
        break;
      }
    }
  }

  /// QR rak berisi kode rak; barcode barang punya 7 bagian dipisah "|".
  Future<void> _handleScanned(String raw) async {
    if (_busy || _submitting) return;
    final code = raw.trim();
    if (code.isEmpty) return;
    _busy = true;
    try {
      if (code.contains('|')) {
        await _scanBarcode(code);
      } else {
        await _scanRack(code);
      }
    } finally {
      await Future.delayed(const Duration(milliseconds: 800));
      _busy = false;
    }
  }

  void _fail(String message) {
    SoundService().playError();
    Toast.show(context, '❌ $message', isError: true);
  }

  Future<void> _scanRack(String code) async {
    final result = await OfflineSaleService.validateRack(code);
    if (!mounted) return;
    if (result['success'] != true) return _fail('${result['message']}');
    final data = result['data'];
    setState(() {
      _rack = Map<String, dynamic>.from(data['rack']);
      _rackItems = List<Map<String, dynamic>>.from(data['items'] ?? []);
    });
    SoundService().playSuccess();
    Toast.show(context,
        '✅ Rak ${_rack!['name']} (${_isBig ? 'lusinan' : 'satuan'})');
  }

  Future<void> _scanBarcode(String code) async {
    if (_rack == null) return _fail('Scan QR rak terlebih dahulu.');
    if (_lines.any((l) => l.barcode == code)) {
      return _fail('Barcode sudah di-scan!');
    }
    final result = await OfflineSaleService.validateBarcode(code, _rack!['id']);
    if (!mounted) return;
    if (result['success'] != true) return _fail('${result['message']}');
    final d = result['data'];
    final dozen = d['type'] == 'DOZEN';
    setState(() => _lines.insert(
        0,
        _Line(
          rackId: _rack!['id'],
          rackName: _rack!['name'],
          isDozen: dozen,
          barcode: code,
          modelId: d['model_id'],
          colorId: d['color_id'],
          sizeId: d['size_id'],
          model: d['model'] ?? '-',
          color: d['color'] ?? '-',
          size: d['size'] ?? '-',
          dozens: dozen ? 1 : 0,
        )));
    SoundService().playSuccess();
    Toast.show(context,
        '✅ ${dozen ? 'Lusinan' : 'Satuan'}: ${d['model'] ?? ''} ${d['color'] ?? ''} ${d['size'] ?? ''}');
  }

  int _reserved(Map<String, dynamic> item) => _lines
      .where((l) =>
          l.isDozen &&
          l.rackId == _rack!['id'] &&
          l.modelId == item['model_id'] &&
          l.colorId == item['color_id'] &&
          l.sizeId == item['size_id'])
      .fold(0, (a, l) => a + l.dozens);

  /// Input jumlah lusin dari stok rak gudang besar yang sedang dipilih.
  Future<void> _openDozenInput() async {
    if (!_isBig) return;
    _scanner.stop();
    final quantities = await showModalBottomSheet<List<int>>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _DozenSheet(
        rackName: '${_rack!['name']}',
        items: _rackItems,
        reserved: _rackItems.map(_reserved).toList(),
      ),
    );

    if (quantities != null && mounted) {
      String? error;
      final additions = <MapEntry<Map<String, dynamic>, int>>[];
      for (var i = 0; i < _rackItems.length; i++) {
        final qty = quantities[i];
        if (qty <= 0) continue;
        final left = (_rackItems[i]['dozens'] as int) - _reserved(_rackItems[i]);
        if (qty > left) {
          error = 'Stok ${_rackItems[i]['model']} hanya tersisa $left lusin.';
          break;
        }
        additions.add(MapEntry(_rackItems[i], qty));
      }
      if (error != null) {
        _fail(error);
      } else if (additions.isNotEmpty) {
        setState(() {
          for (final a in additions) {
            final item = a.key;
            final existing = _lines.where((l) =>
                l.isDozen &&
                l.barcode == null &&
                l.rackId == _rack!['id'] &&
                l.modelId == item['model_id'] &&
                l.colorId == item['color_id'] &&
                l.sizeId == item['size_id']);
            if (existing.isNotEmpty) {
              existing.first.dozens += a.value;
            } else {
              _lines.insert(
                  0,
                  _Line(
                    rackId: _rack!['id'],
                    rackName: _rack!['name'],
                    isDozen: true,
                    modelId: item['model_id'],
                    colorId: item['color_id'],
                    sizeId: item['size_id'],
                    model: item['model'] ?? '-',
                    color: item['color'] ?? '-',
                    size: item['size'] ?? '-',
                    dozens: a.value,
                  ));
            }
          }
        });
      }
    }
    if (mounted) _scanner.start();
  }

  Future<bool> _confirm(String title, String message, String action) async {
    _scanner.stop();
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
    _scanner.start();
    return result ?? false;
  }

  Future<void> _reset() async {
    if (await _confirm('Reset daftar?',
            'Semua barang di daftar penjualan akan dihapus.', 'Reset') &&
        mounted) {
      setState(() {
        _lines.clear();
        _rack = null;
        _rackItems = [];
      });
    }
  }

  Future<bool> _confirmLeave(String what) async {
    if (_lines.isEmpty) return true;
    return _confirm('Peringatan',
        'Ada ${_lines.length} baris yang belum di-submit.\n\nYakin ingin $what?',
        'Ya');
  }

  Future<void> _handleMenuSelection(BuildContext context, String menu) async {
    if (await _confirmLeave('pindah menu') && context.mounted) {
      _scanner.stop();
      NavigationHelper.handleMenuSelection(context, menu,
          currentScreen: 'offline_sale');
    }
  }

  Future<void> _openSubmitSheet() async {
    if (_lines.isEmpty) {
      Toast.show(context, '⚠️ Tambahkan minimal 1 barang terlebih dahulu!',
          isError: true);
      return;
    }
    _scanner.stop();
    final result = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _SubmitSheet(
        summary:
            '$_dozenTotal lusin (${_dozenTotal * _dozenQty} pcs) dan $_pieceTotal pcs satuan akan langsung dikurangi dari stok.',
      ),
    );
    if (result != null && mounted) await _submit(result[0], result[1]);
    if (mounted) _scanner.start();
  }

  Future<void> _submit(String customerName, String notes) async {
    setState(() => _submitting = true);
    try {
      final result = await OfflineSaleService.submit(
        items: _lines.map((l) => l.toItem()).toList(),
        customerName: customerName,
        notes: notes,
      );
      if (!mounted) return;
      if (result['success'] == true) {
        SoundService().playSuccess();
        setState(() {
          _lines.clear();
          _rack = null;
          _rackItems = [];
        });
        await showDialog(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: const Text('Berhasil'),
            content: Text('${result['message']}'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('OK'))
            ],
          ),
        );
      } else {
        SoundService().playError();
        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Gagal'),
            content: Text('${result['message']}'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('OK'))
            ],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _lines.isEmpty,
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
            if (_lines.isNotEmpty || _rack != null)
              IconButton(
                  icon: const Icon(Icons.delete_sweep, color: Colors.white),
                  onPressed: _reset),
          ],
        ),
        drawer: AppDrawer(
            onMenuSelected: (menu) => _handleMenuSelection(context, menu)),
        body: Column(
          children: [
            Expanded(flex: 2, child: _buildScanner()),
            Expanded(flex: 3, child: _buildList()),
          ],
        ),
      ),
    );
  }

  Widget _buildScanner() {
    final rack = _rack;
    final hint = rack == null
        ? 'SCAN QR RAK DULU'
        : _isBig
            ? 'RAK ${rack['name']} • SCAN QR LUSINAN'
            : 'RAK ${rack['name']} • SCAN QR SATUAN';
    return Stack(
      children: [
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
          top: 20,
          left: 0,
          right: 0,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: Colors.black.withOpacity(0.6),
            child: Text(hint,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ),
        if (_isBig)
          Positioned(
            bottom: 16,
            left: 16,
            right: 16,
            child: ElevatedButton.icon(
              onPressed: _openDozenInput,
              icon: const Icon(Icons.edit),
              label: const Text('Input jumlah lusin'),
            ),
          ),
      ],
    );
  }

  Widget _buildList() {
    return Container(
      color: Colors.grey.shade100,
      child: Column(
        children: [
          Container(
            color: Colors.white,
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            child: Text('Total: $_dozenTotal lusin, $_pieceTotal pcs',
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ),
          Expanded(
            child: _lines.isEmpty
                ? const Center(
                    child: Text('Scan rak, lalu scan barang...',
                        style: TextStyle(color: Colors.grey)))
                : ListView.builder(
                    padding: const EdgeInsets.all(8),
                    itemCount: _lines.length,
                    itemBuilder: (_, i) => _lineCard(_lines[i]),
                  ),
          ),
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _submitting ? null : _openSubmitSheet,
                icon: _submitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.send),
                label: Text(_submitting ? 'Memproses...' : 'Submit Penjualan'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue.shade700,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _lineCard(_Line l) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        title: Text('${l.model} ${l.color} ${l.size}',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
        subtitle: Text(
            '${l.isDozen ? 'Lusinan' : 'Satuan'} • Rak ${l.rackName}'
            '${l.barcode != null ? '\n${l.barcode}' : '\n(input jumlah)'}',
            style: const TextStyle(fontSize: 11)),
        isThreeLine: true,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l.isDozen ? '${l.dozens} lusin' : '1 pcs',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            IconButton(
                icon: const Icon(Icons.delete, color: Colors.red),
                onPressed: () => setState(() => _lines.remove(l))),
          ],
        ),
      ),
    );
  }
}

/// Bottom sheet "Input lusin". Owns its text controllers so they are disposed
/// together with the sheet, after its closing animation. Pops the dozens typed
/// per item (same order as [items]), or null when dismissed.
class _DozenSheet extends StatefulWidget {
  final String rackName;
  final List<Map<String, dynamic>> items;
  final List<int> reserved;

  const _DozenSheet(
      {required this.rackName, required this.items, required this.reserved});

  @override
  State<_DozenSheet> createState() => _DozenSheetState();
}

class _DozenSheetState extends State<_DozenSheet> {
  late final List<TextEditingController> _controllers = List.generate(
      widget.items.length, (_) => TextEditingController());

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Input lusin — ${widget.rackName}',
              style:
                  const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (widget.items.isEmpty) const Text('Tidak ada stok di rak ini.'),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (var i = 0; i < widget.items.length; i++)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('${widget.items[i]['model'] ?? '-'}'),
                    subtitle: Text(
                        '${widget.items[i]['color'] ?? '-'} • ${widget.items[i]['size'] ?? '-'} • sisa ${(widget.items[i]['dozens'] as int) - widget.reserved[i]} lusin'),
                    trailing: SizedBox(
                      width: 80,
                      child: TextField(
                        controller: _controllers[i],
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            hintText: '0', border: OutlineInputBorder()),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => Navigator.pop(context, [
                for (final c in _controllers) int.tryParse(c.text.trim()) ?? 0
              ]),
              child: const Text('Tambahkan'),
            ),
          ),
        ],
      ),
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
