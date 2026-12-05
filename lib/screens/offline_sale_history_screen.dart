import 'package:flutter/material.dart';
import '../api/offline_sale_service.dart';
import '../components/toast.dart';

class OfflineSaleHistoryScreen extends StatefulWidget {
  const OfflineSaleHistoryScreen({super.key});

  @override
  State<OfflineSaleHistoryScreen> createState() =>
      _OfflineSaleHistoryScreenState();
}

class _OfflineSaleHistoryScreenState extends State<OfflineSaleHistoryScreen> {
  List<Map<String, dynamic>> _rows = [];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final result = await OfflineSaleService.getHistory();
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      if (result['success'] == true) {
        _rows = List<Map<String, dynamic>>.from(result['data'] ?? []);
      } else {
        _error = result['message']?.toString() ?? 'Gagal memuat riwayat';
      }
    });
  }

  String _formatDate(String? iso) {
    final d = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
    if (d == null) return '-';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  String _rupiah(dynamic v) {
    final n = num.tryParse('$v') ?? 0;
    if (n == 0) return '-';
    final s = n.round().toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write('.');
      buf.write(s[i]);
    }
    return 'Rp $buf';
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
              width: 100,
              child: Text(k, style: TextStyle(color: Colors.grey.shade600))),
          Expanded(
              child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600))),
        ]),
      );

  Future<void> _openDetail(Map<String, dynamic> row) async {
    final result = await OfflineSaleService.getDetail(row['id'].toString());
    if (!mounted) return;
    if (result['success'] != true) {
      Toast.show(context, '❌ ${result['message']}', isError: true);
      return;
    }
    final detail = Map<String, dynamic>.from(result['data']);
    final lines = List<Map<String, dynamic>>.from(detail['details'] ?? []);
    final notes = (detail['notes'] ?? '').toString().trim();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        builder: (ctx, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Detail Penjualan Offline',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            _kv('Tanggal', _formatDate(detail['sale_date'])),
            _kv('Pelanggan', detail['customer_name']?.toString() ?? '-'),
            _kv('Petugas', detail['user']?['name'] ?? '-'),
            _kv('Total Harga', _rupiah(detail['total_price'])),
            _kv('Catatan', notes.isEmpty ? '-' : notes),
            const Divider(height: 24),
            for (final l in lines)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                    '${l['model'] ?? '-'} • ${l['color'] ?? '-'} • ${l['size'] ?? '-'}'),
                subtitle: Text(
                    '${l['type'] == 'DOZEN' ? 'Lusinan' : 'Satuan'} • Rak ${l['rack']?['name'] ?? '-'}'
                    '${l['barcode'] != null ? '\n${l['barcode']}' : ''}',
                    style: const TextStyle(fontSize: 11)),
                isThreeLine: l['barcode'] != null,
                trailing: Text(
                    l['type'] == 'DOZEN'
                        ? '${l['dozens']} lusin'
                        : '1 pcs',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.blue.shade700,
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text('RIWAYAT PENJUALAN OFFLINE',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        centerTitle: true,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: _rows.isEmpty
                      ? ListView(children: const [
                          SizedBox(height: 120),
                          Center(child: Text('Belum ada penjualan offline'))
                        ])
                      : ListView.builder(
                          itemCount: _rows.length,
                          itemBuilder: (_, i) {
                            final r = _rows[i];
                            return Card(
                              margin: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              child: ListTile(
                                title: Text(_formatDate(r['sale_date'])),
                                subtitle: Text(
                                    '${r['customer_name'] ?? 'Tanpa nama'} • ${r['user']?['name'] ?? '-'}\n'
                                    '${r['total_dozens']} lusin, ${r['total_pieces']} pcs'),
                                isThreeLine: true,
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => _openDetail(r),
                              ),
                            );
                          },
                        ),
                ),
    );
  }
}
