import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../api/stock_opname_service.dart';
import '../utils/sound_service.dart';
import 'barcode_scanner_screen.dart';
import 'stock_opname_detail_screen.dart';

/// Menghitung satu rak: scan semua barang (kamera atau scanner fisik), lihat
/// selisih terhadap sistem, lalu simpan. Hasil scan disimpan sebagai draft di
/// HP supaya tidak hilang bila aplikasi tertutup.
class StockOpnameCountScreen extends StatefulWidget {
  final OpnameRack rack;

  const StockOpnameCountScreen({super.key, required this.rack});

  @override
  State<StockOpnameCountScreen> createState() => _StockOpnameCountScreenState();
}

class _StockOpnameCountScreenState extends State<StockOpnameCountScreen> {
  static const _storage = FlutterSecureStorage();

  final List<OpnameScan> _scans = [];

  /// Barcode yang sudah di-scan; dipakai kamera untuk menolak duplikat.
  final List<String> _codes = [];
  final _input = TextEditingController();
  final _inputFocus = FocusNode();

  /// Pemeriksaan dijalankan berurutan agar scanner cepat tidak saling menimpa.
  Future<void> _queue = Future.value();
  int _pending = 0;
  bool _saving = false;

  String get _draftKey => 'stock_opname_draft_${widget.rack.id}';

  @override
  void initState() {
    super.initState();
    _restoreDraft();
  }

  @override
  void dispose() {
    _input.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  Future<void> _restoreDraft() async {
    try {
      final saved = await _storage.read(key: _draftKey);
      if (saved == null || !mounted) return;
      final scans = (jsonDecode(saved) as List<dynamic>)
          .map((e) => OpnameScan.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      if (scans.isEmpty) return;
      setState(() {
        for (final scan in scans) {
          if (!_codes.contains(scan.barcode)) {
            _scans.add(scan);
            _codes.add(scan.barcode);
          }
        }
      });
      _message('Melanjutkan hitungan sebelumnya (${scans.length} barcode)');
    } catch (_) {
      // Draft rusak: mulai dari kosong.
    }
  }

  Future<void> _saveDraft() async {
    try {
      if (_scans.isEmpty) {
        await _storage.delete(key: _draftKey);
      } else {
        await _storage.write(key: _draftKey, value: jsonEncode(_scans.map((s) => s.toJson()).toList()));
      }
    } catch (_) {
      // Draft hanya cadangan; hitungan di layar tetap ada.
    }
  }

  void _message(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        backgroundColor: error ? Colors.red.shade700 : null,
        duration: Duration(seconds: error ? 3 : 2),
      ));
  }

  /// [toast] menampilkan pesan di layar kamera bila scan datang dari kamera.
  Future<void> _addBarcode(String raw, {void Function(String, {bool isError})? toast}) {
    final barcode = raw.trim();
    if (barcode.isEmpty) return Future.value();
    setState(() => _pending++);
    return _queue = _queue.then((_) => _check(barcode, toast)).whenComplete(() {
      if (mounted) setState(() => _pending--);
    });
  }

  Future<void> _check(String barcode, void Function(String, {bool isError})? toast) async {
    void report(String text, {bool error = false}) {
      if (error) SoundService().playError();
      if (toast != null) {
        toast(text, isError: error);
      } else {
        _message(text, error: error);
      }
    }

    if (_codes.contains(barcode)) {
      report('Barcode sudah pernah di-scan', error: true);
      return;
    }
    if (_scans.any((s) => s.covers.contains(barcode))) {
      report('Sudah terhitung dalam barcode lusinan', error: true);
      return;
    }
    try {
      final scan = await StockOpnameService.check(widget.rack.id, barcode);
      if (!mounted) return;
      // Lusinan menggantikan satuan di dalamnya yang sudah lebih dulu di-scan.
      final replaced = _scans.where((s) => scan.covers.contains(s.barcode)).length;
      setState(() {
        _scans.removeWhere((s) => scan.covers.contains(s.barcode));
        _codes.removeWhere(scan.covers.contains);
        _scans.insert(0, scan);
        _codes.add(scan.barcode);
      });
      await _saveDraft();
      final label = '${scan.model} ${scan.color} ${scan.size} (+${scan.units})';
      if (scan.result != 'found') {
        report('$label — ${scan.note ?? scan.result}', error: true);
      } else {
        report(replaced > 0 ? '$label, $replaced satuan di dalamnya digabung' : label);
      }
    } catch (e) {
      report(e.toString(), error: true);
    }
  }

  Future<void> _scanWithCamera() async {
    void Function(String, {bool isError})? toast;
    String instruction() => 'Scan barang di rak ${widget.rack.code}\n$_counted pcs terhitung';

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BarcodeScannerScreen(
          title: 'Stock Opname',
          instruction: instruction(),
          scanType: ScanType.barcode,
          scannedBarcodes: _codes,
          onInstructionUpdate: instruction,
          onError: (show) => toast = show,
          onScanResult: (code) => _addBarcode(code, toast: toast),
        ),
      ),
    );
  }

  int get _counted => _scans.fold(0, (sum, s) => sum + s.units);
  int get _expected => widget.rack.items.fold(0, (sum, i) => sum + i.quantity);

  /// Per model/warna/ukuran: qty sistem vs hasil hitung.
  List<({String label, int system, int counted})> get _rows {
    final rows = <String, ({String label, int system, int counted})>{
      for (final item in widget.rack.items)
        item.key: (label: '${item.model} • ${item.color} • ${item.size}', system: item.quantity, counted: 0),
    };
    for (final scan in _scans) {
      final row = rows[scan.key] ?? (label: '${scan.model} • ${scan.color} • ${scan.size}', system: 0, counted: 0);
      rows[scan.key] = (label: row.label, system: row.system, counted: row.counted + scan.units);
    }
    return rows.values.toList()..sort((a, b) => a.label.compareTo(b.label));
  }

  Future<void> _submit() async {
    final notes = TextEditingController();
    final difference = _counted - _expected;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Simpan hasil opname?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Sistem $_expected pcs, fisik $_counted pcs (selisih ${difference > 0 ? '+' : ''}$difference).'),
            const SizedBox(height: 8),
            const Text('Stok di sistem tidak diubah; hasil disimpan sebagai laporan.'),
            TextField(controller: notes, decoration: const InputDecoration(labelText: 'Catatan (opsional)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Simpan')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    try {
      await _queue;
      final result = await StockOpnameService.submit(widget.rack.id, List.of(_codes), notes.text.trim());
      _scans.clear();
      _codes.clear();
      await _saveDraft();
      if (!mounted) return;
      await Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => StockOpnameDetailScreen(id: result['id'] as String, initial: result)),
      );
    } catch (e) {
      _message(e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _remove(OpnameScan scan) {
    setState(() {
      _scans.remove(scan);
      _codes.remove(scan.barcode);
    });
    _saveDraft();
  }

  @override
  Widget build(BuildContext context) {
    final busy = _saving || _pending > 0;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.blue.shade700,
          foregroundColor: Colors.white,
          title: Text('Opname ${widget.rack.code}'),
          bottom: TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Colors.white,
            tabs: [const Tab(text: 'Ringkasan'), Tab(text: 'Hasil Scan (${_scans.length})')],
          ),
        ),
        body: Column(
          children: [
            Container(
              width: double.infinity,
              color: Colors.blue.shade50,
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${widget.rack.name}${widget.rack.warehouse == null ? '' : ' · ${widget.rack.warehouse}'}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text('Sistem $_expected pcs · Terhitung $_counted pcs'),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _input,
                    focusNode: _inputFocus,
                    autofocus: true,
                    enabled: !_saving,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: Colors.white,
                      border: const OutlineInputBorder(),
                      hintText: 'Scan / ketik barcode',
                      suffixIcon: _pending > 0
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                            )
                          : null,
                    ),
                    // Scanner fisik mengirim Enter setelah tiap barcode.
                    onSubmitted: (value) {
                      _input.clear();
                      _inputFocus.requestFocus();
                      _addBarcode(value);
                    },
                  ),
                ],
              ),
            ),
            Expanded(child: TabBarView(children: [_buildSummary(), _buildScans()])),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _saving ? null : _scanWithCamera,
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('Scan Kamera'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: busy ? null : _submit,
                    child: Text(_saving ? 'Menyimpan...' : 'Selesai & Simpan'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSummary() {
    final rows = _rows;
    if (rows.isEmpty) {
      return const Center(child: Text('Menurut sistem rak ini kosong.'));
    }
    return ListView.separated(
      itemCount: rows.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, index) {
        final row = rows[index];
        final difference = row.counted - row.system;
        return ListTile(
          dense: true,
          title: Text(row.label),
          subtitle: Text('Sistem ${row.system} · Fisik ${row.counted}'),
          trailing: Icon(
            difference == 0 ? Icons.check_circle : (difference < 0 ? Icons.remove_circle_outline : Icons.add_circle),
            color: difference == 0 ? Colors.green : (difference < 0 ? Colors.orange : Colors.red),
          ),
        );
      },
    );
  }

  Widget _buildScans() {
    if (_scans.isEmpty) {
      return const Center(child: Text('Belum ada barang yang di-scan.'));
    }
    return ListView.separated(
      itemCount: _scans.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, index) {
        final scan = _scans[index];
        final problem = scan.result != 'found';
        return ListTile(
          dense: true,
          title: Text('${scan.model} • ${scan.color} • ${scan.size}  (+${scan.units})'),
          subtitle: Text(
            problem ? '${scan.barcode}\n${scan.note ?? scan.result}' : scan.barcode,
            style: problem ? TextStyle(color: Colors.red.shade700) : null,
          ),
          trailing: IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Hapus',
            onPressed: _saving ? null : () => _remove(scan),
          ),
        );
      },
    );
  }
}
