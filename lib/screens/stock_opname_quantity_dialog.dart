import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../api/stock_opname_service.dart';

/// Hasil dialog: [entry] null berarti input jumlah barang [key] dihapus.
typedef OpnameQuantityResult = ({String key, OpnameTyped? entry});

/// Mengetik jumlah satu barang dalam lusin dan satuan. Tanpa [target], user
/// memilih dulu model, warna, dan ukuran barang yang tidak ada di daftar.
class StockOpnameQuantityDialog extends StatefulWidget {
  final ({String key, String model, String color, String size})? target;
  final Map<String, OpnameTyped> typed;

  /// Pcs hasil scan per barang, untuk memberi tahu apa yang diganti.
  final int Function(String key) scanned;

  const StockOpnameQuantityDialog({super.key, this.target, required this.typed, required this.scanned});

  @override
  State<StockOpnameQuantityDialog> createState() => _StockOpnameQuantityDialogState();
}

class _StockOpnameQuantityDialogState extends State<StockOpnameQuantityDialog> {
  static const _dozen = 12;

  final _dozens = TextEditingController();
  final _pieces = TextEditingController();
  OpnameOptions? _options;
  String? _error;
  OpnameOption? _model;
  OpnameOption? _color;
  OpnameOption? _size;

  bool get _adding => widget.target == null;

  String? get _key {
    if (!_adding) return widget.target!.key;
    if (_model == null || _color == null || _size == null) return null;
    return '${_model!.id}|${_color!.id}|${_size!.id}';
  }

  int get _total => (int.tryParse(_dozens.text) ?? 0) * _dozen + (int.tryParse(_pieces.text) ?? 0);

  /// Belum mengisi apa pun tidak sama dengan nol.
  bool get _valid => _key != null && (_dozens.text.isNotEmpty || _pieces.text.isNotEmpty);

  @override
  void initState() {
    super.initState();
    final current = widget.typed[widget.target?.key];
    if (current != null) {
      _dozens.text = '${current.quantity ~/ _dozen}';
      _pieces.text = '${current.quantity % _dozen}';
    }
    if (_adding) _loadOptions();
  }

  @override
  void dispose() {
    _dozens.dispose();
    _pieces.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    setState(() => _error = null);
    try {
      final options = await StockOpnameService.options();
      if (mounted) setState(() => _options = options);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  void _save() {
    final key = _key;
    if (!_valid || key == null) return;
    final ids = key.split('|');
    Navigator.pop<OpnameQuantityResult>(context, (
      key: key,
      entry: OpnameTyped(
        modelId: ids[0],
        colorId: ids[1],
        sizeId: ids[2],
        model: _adding ? _model!.name : widget.target!.model,
        color: _adding ? _color!.name : widget.target!.color,
        size: _adding ? _size!.name : widget.target!.size,
        quantity: _total,
      ),
    ));
  }

  Widget _picker(String label, List<OpnameOption> options, OpnameOption? value, void Function(OpnameOption?) onChanged) {
    return DropdownButtonFormField<OpnameOption>(
      isExpanded: true,
      initialValue: value,
      decoration: InputDecoration(labelText: label),
      items: [for (final o in options) DropdownMenuItem(value: o, child: Text(o.name, overflow: TextOverflow.ellipsis))],
      onChanged: (selected) => setState(() => onChanged(selected)),
    );
  }

  Widget _number(String label, TextEditingController controller, {bool autofocus = false}) {
    return Expanded(
      child: TextField(
        controller: controller,
        autofocus: autofocus,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
        decoration: InputDecoration(labelText: label, hintText: '0'),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _save(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final key = _key;
    final current = key == null ? null : widget.typed[key];
    final fromScan = key == null ? 0 : widget.scanned(key);
    final notes = [
      if (fromScan > 0) 'Menggantikan hasil scan $fromScan pcs',
      if (_adding && current != null) 'Menggantikan input ${current.quantity} pcs',
    ];

    return AlertDialog(
      title: Text(_adding ? 'Tambah barang' : 'Input jumlah'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!_adding) Text('${widget.target!.model} • ${widget.target!.color} • ${widget.target!.size}'),
            if (_adding && _error != null) ...[
              Text(_error!, style: TextStyle(color: Colors.red.shade700)),
              TextButton(onPressed: _loadOptions, child: const Text('Coba lagi')),
            ],
            if (_adding && _error == null && _options == null) const LinearProgressIndicator(),
            if (_adding && _options != null) ...[
              _picker('Model', _options!.models, _model, (v) => _model = v),
              _picker('Warna', _options!.colors, _color, (v) => _color = v),
              _picker('Ukuran', _options!.sizes, _size, (v) => _size = v),
            ],
            Row(children: [
              _number('Lusin', _dozens, autofocus: !_adding),
              const SizedBox(width: 12),
              _number('Satuan (pcs)', _pieces),
            ]),
            const SizedBox(height: 8),
            Text('Total $_total pcs', style: const TextStyle(fontWeight: FontWeight.bold)),
            for (final note in notes) Text(note, style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
          ],
        ),
      ),
      actions: [
        if (!_adding && current != null)
          TextButton(
            onPressed: () => Navigator.pop<OpnameQuantityResult>(context, (key: key!, entry: null)),
            child: Text(fromScan > 0 ? 'Pakai hasil scan' : 'Hapus input'),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
        ElevatedButton(onPressed: _valid ? _save : null, child: const Text('Simpan jumlah')),
      ],
    );
  }
}
