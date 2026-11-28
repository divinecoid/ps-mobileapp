import 'package:flutter/material.dart';
import '../api/stock_opname_service.dart';

/// Hasil satu stock opname.
class StockOpnameDetailScreen extends StatefulWidget {
  final String id;

  /// Hasil yang baru saja disimpan, agar tidak perlu memuat ulang.
  final Map<String, dynamic>? initial;

  const StockOpnameDetailScreen({super.key, required this.id, this.initial});

  @override
  State<StockOpnameDetailScreen> createState() => _StockOpnameDetailScreenState();
}

class _StockOpnameDetailScreenState extends State<StockOpnameDetailScreen> {
  static const _resultLabel = {
    'missing': 'Tidak ditemukan di rak',
    'wrong_rack': 'Salah rak',
    'not_in_system': 'Tidak ada di sistem',
    'duplicate': 'Sudah terhitung',
    'unknown': 'Tidak dikenali',
  };

  Map<String, dynamic>? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    _data = widget.initial;
    if (_data == null) _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final data = await StockOpnameService.detail(widget.id);
      if (mounted) setState(() => _data = data);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.blue.shade700,
        foregroundColor: Colors.white,
        title: const Text('Hasil Stock Opname'),
      ),
      body: _data != null
          ? _buildResult(_data!)
          : Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!),
                        TextButton(onPressed: _load, child: const Text('Coba lagi')),
                      ],
                    ),
            ),
    );
  }

  Widget _buildResult(Map<String, dynamic> data) {
    final items = (data['items'] as List<dynamic>? ?? []);
    final problems = (data['problems'] as List<dynamic>? ?? []);
    final difference = (data['difference'] as num?)?.toInt() ?? 0;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          '${data['rack']?['code'] ?? '-'} - ${data['rack']?['name'] ?? ''}',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        Text('Dihitung oleh ${data['user'] ?? '-'}'),
        if ((data['notes'] ?? '').toString().isNotEmpty) Text('Catatan: ${data['notes']}'),
        const SizedBox(height: 12),
        Text(
          'Sistem ${data['system_qty']} pcs · Fisik ${data['counted_qty']} pcs · '
          'Selisih ${difference > 0 ? '+' : ''}$difference',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: difference == 0 ? Colors.green.shade700 : Colors.red.shade700,
          ),
        ),
        const Divider(height: 32),
        const Text('Per barang', style: TextStyle(fontWeight: FontWeight.bold)),
        ...items.map((item) {
          final diff = (item['difference'] as num?)?.toInt() ?? 0;
          return ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text('${item['model']} • ${item['color']} • ${item['size']}'),
            subtitle: Text(
              'Sistem ${item['system_qty']} · Fisik ${item['counted_qty']}${item['manual'] == true ? ' (diketik)' : ''}',
            ),
            trailing: Text(
              diff == 0 ? 'Cocok' : '${diff > 0 ? '+' : ''}$diff',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: diff == 0 ? Colors.green.shade700 : Colors.red.shade700,
              ),
            ),
          );
        }),
        if (problems.isNotEmpty) ...[
          const Divider(height: 32),
          Text('Perlu dicek (${problems.length})', style: const TextStyle(fontWeight: FontWeight.bold)),
          ...problems.map((p) => ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(_resultLabel[p['result']] ?? p['result'].toString()),
                subtitle: Text([p['barcode'], p['note']].where((v) => v != null).join('\n')),
              )),
        ],
      ],
    );
  }
}
