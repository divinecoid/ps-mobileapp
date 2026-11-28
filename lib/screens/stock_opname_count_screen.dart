import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../api/stock_opname_service.dart';
import '../utils/sound_service.dart';
import 'barcode_scanner_screen.dart';
import 'stock_opname_detail_screen.dart';
import 'stock_opname_quantity_dialog.dart';

/// Menghitung satu rak: scan barang (kamera atau scanner fisik) atau ketik
/// jumlahnya, lihat selisih terhadap sistem, lalu simpan. Hitungan disimpan
/// sebagai draft di HP supaya tidak hilang bila aplikasi tertutup.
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

  /// Jumlah yang diketik per barang (key model|warna|ukuran).
  final Map<String, OpnameTyped> _typed = {};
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
      final draft = jsonDecode(saved);
      // Versi pertama hanya menyimpan daftar scan.
      final scans = ((draft is List ? draft : draft['scans']) as List<dynamic>? ?? [])
          .map((e) => OpnameScan.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      final typed = ((draft is List ? null : draft['typed']) as List<dynamic>? ?? [])
          .map((e) => OpnameTyped.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      if (scans.isEmpty && typed.isEmpty) return;
      setState(() {
        for (final entry in typed) {
          _typed['${entry.modelId}|${entry.colorId}|${entry.sizeId}'] = entry;
        }
        for (final scan in scans) {
          if (!_codes.contains(scan.barcode)) {
            _scans.add(scan);
            _codes.add(scan.barcode);
          }
        }
      });
      _message('Melanjutkan hitungan sebelumnya (${scans.length} barcode, ${typed.length} jumlah diketik)');
    } catch (_) {
      // Draft rusak: mulai dari kosong.
    }
  }

  Future<void> _saveDraft() async {
    try {
      if (_scans.isEmpty && _typed.isEmpty) {
        await _storage.delete(key: _draftKey);
      } else {
        await _storage.write(
          key: _draftKey,
          value: jsonEncode({
            'scans': [for (final s in _scans) s.toJson()],
            'typed': [for (final t in _typed.values) t.toJson()],
          }),
        );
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
      } else if (_typed.containsKey(scan.key)) {
        report('Jumlah ${scan.model} ${scan.color} ${scan.size} sudah diketik, scan ini tidak menambah hitungan', error: true);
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

  int get _counted => _rows.fold(0, (sum, r) => sum + r.counted);
  int get _expected => widget.rack.items.fold(0, (sum, i) => sum + i.quantity);

  int _scanned(String key) => _scans.where((s) => s.key == key).fold(0, (sum, s) => sum + s.units);

  /// Per model/warna/ukuran: qty sistem vs hasil hitung.
  List<_Row> get _rows {
    final rows = <String, _Row>{
      for (final item in widget.rack.items)
        item.key: _Row(item.key, item.model, item.color, item.size, system: item.quantity),
    };
    for (final scan in _scans) {
      rows.putIfAbsent(scan.key, () => _Row(scan.key, scan.model, scan.color, scan.size)).counted += scan.units;
    }
    // Jumlah yang diketik adalah total barang itu, apa pun hasil scannya.
    _typed.forEach((key, entry) {
      rows.putIfAbsent(key, () => _Row(key, entry.model, entry.color, entry.size))
        ..counted = entry.quantity
        ..typed = true;
    });
    return rows.values.toList()..sort((a, b) => a.label.compareTo(b.label));
  }

  /// Mengetik jumlah satu barang; tanpa [row] menambah barang yang tidak terdaftar.
  Future<void> _editQuantity([_Row? row]) async {
    final result = await showDialog<OpnameQuantityResult>(
      context: context,
      builder: (_) => StockOpnameQuantityDialog(
        target: row == null ? null : (key: row.key, model: row.model, color: row.color, size: row.size),
        typed: _typed,
        scanned: _scanned,
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      final entry = result.entry;
      if (entry == null) {
        _typed.remove(result.key);
      } else {
        _typed[result.key] = entry;
      }
    });
    await _saveDraft();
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
            if (_typed.isNotEmpty) Text('${_typed.length} barang memakai jumlah yang diketik.'),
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
      final result = await StockOpnameService.submit(
        widget.rack.id,
        List.of(_codes),
        List.of(_typed.values),
        notes.text.trim(),
      );
      _scans.clear();
      _codes.clear();
      _typed.clear();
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
                  const Text('Scan barang, atau ketuk barang di Ringkasan untuk mengetik jumlah.', style: TextStyle(fontSize: 12)),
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
    // Baris terakhir: tombol untuk barang yang tidak ada di daftar.
    return ListView.separated(
      itemCount: rows.length + 1,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, index) {
        if (index == rows.length) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                if (rows.isEmpty)
                  const Padding(padding: EdgeInsets.only(bottom: 12), child: Text('Menurut sistem rak ini kosong.')),
                OutlinedButton.icon(
                  onPressed: _saving ? null : () => _editQuantity(),
                  icon: const Icon(Icons.add),
                  label: const Text('Tambah barang'),
                ),
              ],
            ),
          );
        }
        final row = rows[index];
        final difference = row.counted - row.system;
        return ListTile(
          dense: true,
          onTap: _saving ? null : () => _editQuantity(row),
          title: Text(row.label),
          subtitle: Text('Sistem ${row.system} · Fisik ${row.counted}${row.typed ? ' (diketik)' : ''}'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                difference == 0 ? Icons.check_circle : (difference < 0 ? Icons.remove_circle_outline : Icons.add_circle),
                color: difference == 0 ? Colors.green : (difference < 0 ? Colors.orange : Colors.red),
              ),
              const SizedBox(width: 12),
              Icon(Icons.edit_outlined, size: 20, color: Colors.grey.shade600),
            ],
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

/// Satu baris ringkasan hitungan.
class _Row {
  final String key;
  final String model;
  final String color;
  final String size;
  final int system;
  int counted = 0;
  bool typed = false;

  _Row(this.key, this.model, this.color, this.size, {this.system = 0});

  String get label => '$model • $color • $size';
}
