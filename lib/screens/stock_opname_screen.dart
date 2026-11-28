import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../api/stock_opname_service.dart';
import '../components/app_drawer.dart';
import '../utils/navigation_helper.dart';
import 'barcode_scanner_screen.dart';
import 'stock_opname_count_screen.dart';
import 'stock_opname_detail_screen.dart';

/// Riwayat stock opname + tombol untuk mulai menghitung satu rak.
class StockOpnameScreen extends StatefulWidget {
  const StockOpnameScreen({super.key});

  @override
  State<StockOpnameScreen> createState() => _StockOpnameScreenState();
}

class _StockOpnameScreenState extends State<StockOpnameScreen> {
  List<Map<String, dynamic>> _history = [];
  String? _error;
  bool _loading = true;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final history = await StockOpnameService.history();
      if (!mounted) return;
      setState(() => _history = history);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _scanRack() async {
    var handled = false;
    String? code;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (scannerContext) => BarcodeScannerScreen(
          title: 'Scan QR Rak',
          instruction: 'Scan QR Code rak yang akan dihitung',
          scanType: ScanType.qrCode,
          onScanResult: (value) async {
            if (handled) return;
            handled = true;
            code = value.trim();
            Navigator.pop(scannerContext);
          },
        ),
      ),
    );
    if (code != null) await _openRack(code!);
  }

  Future<void> _typeRackCode() async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Kode Rak'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Ketik atau scan kode rak'),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Mulai')),
        ],
      ),
    );
    if (code != null && code.trim().isNotEmpty) await _openRack(code.trim());
  }

  Future<void> _openRack(String code) async {
    setState(() => _opening = true);
    try {
      final rack = await StockOpnameService.rack(code);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => StockOpnameCountScreen(rack: rack)),
      );
      if (mounted) await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.blue.shade700,
        leading: Builder(
          builder: (context) => IconButton(
            icon: const Icon(Icons.menu, color: Colors.white),
            onPressed: () => Scaffold.of(context).openDrawer(),
          ),
        ),
        title: const Text('Stock Opname', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.keyboard, color: Colors.white),
            tooltip: 'Ketik kode rak',
            onPressed: _opening ? null : _typeRackCode,
          ),
        ],
      ),
      drawer: AppDrawer(
        onMenuSelected: (menu) => NavigationHelper.handleMenuSelection(context, menu, currentScreen: 'stock_opname'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _opening ? null : _scanRack,
        backgroundColor: Colors.blue.shade700,
        icon: const Icon(Icons.qr_code_scanner, color: Colors.white),
        label: Text(_opening ? 'Memuat...' : 'Mulai Opname', style: const TextStyle(color: Colors.white)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(onRefresh: _load, child: _buildList()),
    );
  }

  Widget _buildList() {
    if (_error != null || _history.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(32),
        children: [
          Icon(_error != null ? Icons.error_outline : Icons.inventory_2_outlined, size: 80, color: Colors.blue.shade200),
          const SizedBox(height: 16),
          Text(
            _error ?? 'Belum ada stock opname.\nTekan "Mulai Opname" lalu scan QR rak.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, color: Colors.grey[600]),
          ),
        ],
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
      itemCount: _history.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final row = _history[index];
        final difference = (row['difference'] as num?)?.toInt() ?? 0;
        final createdAt = DateTime.tryParse(row['created_at']?.toString() ?? '')?.toLocal();
        return Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            title: Text('${row['rack']?['code'] ?? '-'} - ${row['rack']?['name'] ?? ''}'),
            subtitle: Text(
              '${createdAt == null ? '' : DateFormat('dd/MM/yyyy HH:mm').format(createdAt)} · ${row['user'] ?? '-'}\n'
              'Sistem ${row['system_qty']} · Fisik ${row['counted_qty']}',
            ),
            isThreeLine: true,
            trailing: Text(
              difference == 0 ? 'Cocok' : '${difference > 0 ? '+' : ''}$difference',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: difference == 0 ? Colors.green.shade700 : Colors.red.shade700,
              ),
            ),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => StockOpnameDetailScreen(id: row['id'] as String)),
            ),
          ),
        );
      },
    );
  }
}
