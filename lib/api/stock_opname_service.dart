import 'package:dio/dio.dart';
import 'http_client.dart';

/// Satu baris stok menurut sistem (model + warna + ukuran) di rak.
class OpnameExpectedItem {
  final String key;
  final String model;
  final String color;
  final String size;
  final int quantity;

  OpnameExpectedItem.fromJson(Map<String, dynamic> json)
      : key = json['key'] as String,
        model = json['model'] as String? ?? '-',
        color = json['color'] as String? ?? '-',
        size = json['size'] as String? ?? '-',
        quantity = (json['quantity'] as num?)?.toInt() ?? 0;
}

class OpnameRack {
  final String id;
  final String code;
  final String name;
  final String? warehouse;
  final List<OpnameExpectedItem> items;

  OpnameRack.fromJson(Map<String, dynamic> json)
      : id = json['rack']['id'] as String,
        code = json['rack']['code'] as String,
        name = json['rack']['name'] as String? ?? '',
        warehouse = json['rack']['warehouse'] as String?,
        items = (json['items'] as List<dynamic>? ?? [])
            .map((e) => OpnameExpectedItem.fromJson(Map<String, dynamic>.from(e)))
            .toList();
}

/// Hasil cek satu barcode. Disimpan juga sebagai draft, karena itu bisa toJson.
class OpnameScan {
  final String barcode;
  final String key;
  final String model;
  final String color;
  final String size;
  final int units;
  final String result;
  final String? note;

  /// Barcode satuan yang sudah termasuk dalam barcode lusinan ini.
  final List<String> covers;

  OpnameScan.fromJson(Map<String, dynamic> json)
      : barcode = json['barcode'] as String,
        key = json['key'] as String,
        model = json['model'] as String? ?? '-',
        color = json['color'] as String? ?? '-',
        size = json['size'] as String? ?? '-',
        units = (json['units'] as num?)?.toInt() ?? 1,
        result = json['result'] as String,
        note = json['note'] as String?,
        covers = List<String>.from(json['covers'] as List<dynamic>? ?? []);

  Map<String, dynamic> toJson() => {
        'barcode': barcode,
        'key': key,
        'model': model,
        'color': color,
        'size': size,
        'units': units,
        'result': result,
        'note': note,
        'covers': covers,
      };
}

/// Jumlah yang diketik untuk satu barang; menjadi total barang itu.
/// Disimpan juga sebagai draft, karena itu bisa toJson.
class OpnameTyped {
  final String modelId;
  final String colorId;
  final String sizeId;
  final String model;
  final String color;
  final String size;
  final int quantity;

  OpnameTyped({
    required this.modelId,
    required this.colorId,
    required this.sizeId,
    required this.model,
    required this.color,
    required this.size,
    required this.quantity,
  });

  OpnameTyped.fromJson(Map<String, dynamic> json)
      : modelId = json['model_id'] as String,
        colorId = json['color_id'] as String,
        sizeId = json['size_id'] as String,
        model = json['model'] as String? ?? '-',
        color = json['color'] as String? ?? '-',
        size = json['size'] as String? ?? '-',
        quantity = (json['quantity'] as num).toInt();

  Map<String, dynamic> toJson() => {
        'model_id': modelId,
        'color_id': colorId,
        'size_id': sizeId,
        'model': model,
        'color': color,
        'size': size,
        'quantity': quantity,
      };
}

class OpnameOption {
  final String id;
  final String name;

  OpnameOption.fromJson(Map<String, dynamic> json)
      : id = json['id'] as String,
        name = json['name'] as String? ?? '-';
}

/// Pilihan untuk menambah barang yang tidak ada di daftar rak.
class OpnameOptions {
  final List<OpnameOption> models;
  final List<OpnameOption> colors;
  final List<OpnameOption> sizes;

  OpnameOptions.fromJson(Map<String, dynamic> json)
      : models = _list(json['models']),
        colors = _list(json['colors']),
        sizes = _list(json['sizes']);

  static List<OpnameOption> _list(dynamic data) => (data as List<dynamic>? ?? [])
      .map((e) => OpnameOption.fromJson(Map<String, dynamic>.from(e)))
      .toList();
}

/// Semua method melempar [String] berisi pesan error yang siap ditampilkan.
class StockOpnameService {
  static Future<dynamic> _data(Future<Response> Function() call, String fallback) async {
    try {
      final response = await call();
      if (response.data['success'] == false) {
        throw response.data['message']?.toString() ?? fallback;
      }
      return response.data['data'];
    } on DioException catch (e) {
      final body = e.response?.data;
      if (body is Map && body['message'] != null) {
        throw body['message'].toString();
      }
      throw '$fallback Periksa koneksi Anda.';
    }
  }

  static Future<OpnameRack> rack(String code) async {
    final data = await _data(
      () => ApiClient.dio.get('/stock-opname/rack', queryParameters: {'code': code}),
      'Gagal memuat rak.',
    );
    return OpnameRack.fromJson(Map<String, dynamic>.from(data));
  }

  static Future<OpnameScan> check(String rackId, String barcode) async {
    final data = await _data(
      () => ApiClient.dio.post('/stock-opname/check', data: {'rack_id': rackId, 'barcode': barcode}),
      'Gagal memeriksa barcode.',
    );
    return OpnameScan.fromJson(Map<String, dynamic>.from(data));
  }

  static Future<OpnameOptions> options() async {
    final data = await _data(() => ApiClient.dio.get('/stock-opname/options'), 'Gagal memuat daftar barang.');
    return OpnameOptions.fromJson(Map<String, dynamic>.from(data));
  }

  /// Menyimpan hasil hitung. Stok sistem tidak diubah.
  static Future<Map<String, dynamic>> submit(
    String rackId,
    List<String> barcodes,
    List<OpnameTyped> manual,
    String notes,
  ) async {
    final data = await _data(
      () => ApiClient.dio.post(
        '/stock-opname',
        data: {
          'rack_id': rackId,
          'barcodes': barcodes,
          'manual': [for (final m in manual) m.toJson()],
          'notes': notes,
        },
        // Rak dengan ribuan barcode butuh waktu lebih lama.
        options: Options(sendTimeout: const Duration(minutes: 2), receiveTimeout: const Duration(minutes: 2)),
      ),
      'Gagal menyimpan stock opname.',
    );
    return Map<String, dynamic>.from(data);
  }

  static Future<List<Map<String, dynamic>>> history() async {
    final data = await _data(
      () => ApiClient.dio.get('/stock-opname', queryParameters: {'per_page': 50}),
      'Gagal memuat riwayat.',
    );
    return (data as List<dynamic>).map((e) => Map<String, dynamic>.from(e)).toList();
  }

  static Future<Map<String, dynamic>> detail(String id) async {
    final data = await _data(() => ApiClient.dio.get('/stock-opname/$id'), 'Gagal memuat hasil.');
    return Map<String, dynamic>.from(data);
  }
}
