import 'package:dio/dio.dart';
import 'http_client.dart';

class OfflineSaleService {
  static Map<String, dynamic> _error(DioException e, String fallback) {
    if (e.response != null && e.response!.data is Map) {
      final responseData = e.response!.data as Map;
      return {
        'success': false,
        'message': responseData['message'] ?? fallback,
        'data': responseData['data'],
      };
    }
    return {'success': false, 'message': 'Network error: ${e.message}'};
  }

  static Future<Map<String, dynamic>> _post(
      String path, Map<String, dynamic> body, String fallback) async {
    try {
      final response = await ApiClient.dio.post('/offline-sales/$path', data: body);
      return {
        'success': true,
        'message': response.data['message'],
        'data': response.data['data'],
      };
    } on DioException catch (e) {
      return _error(e, fallback);
    } catch (e) {
      return {'success': false, 'message': 'Unexpected error: $e'};
    }
  }

  /// QR rak -> data['rack'] (id, code, name, warehouse, type BESAR|KECIL) dan
  /// data['items'] (stok rak gudang besar per model/warna/ukuran).
  static Future<Map<String, dynamic>> validateRack(String code) =>
      _post('validate-rack', {'code': code}, 'Rak tidak valid');

  /// Barcode lusinan (rak gudang besar) atau satuan (rak gudang kecil).
  static Future<Map<String, dynamic>> validateBarcode(
          String barcode, String rackId) =>
      _post('validate-barcode', {'barcode': barcode, 'rack_id': rackId},
          'Barcode tidak valid');

  /// [items]: {rack_id, barcode} atau {rack_id, dozens, model_id, color_id,
  /// size_id}, plus sell_price opsional.
  static Future<Map<String, dynamic>> submit({
    required List<Map<String, dynamic>> items,
    String? customerName,
    String? notes,
  }) =>
      _post(
          'submit',
          {
            'items': items,
            if (customerName != null && customerName.isNotEmpty)
              'customer_name': customerName,
            if (notes != null && notes.isNotEmpty) 'notes': notes,
          },
          'Gagal menyimpan penjualan offline');

  static Future<Map<String, dynamic>> getHistory(
      {int page = 1, int limit = 50}) async {
    try {
      final response = await ApiClient.dio.get('/offline-sales',
          queryParameters: {'page': page, 'per_page': limit});
      return {'success': true, 'data': response.data['data']};
    } on DioException catch (e) {
      return _error(e, 'Gagal memuat riwayat');
    } catch (e) {
      return {'success': false, 'message': 'Unexpected error: $e'};
    }
  }

  static Future<Map<String, dynamic>> getDetail(String id) async {
    try {
      final response = await ApiClient.dio.get('/offline-sales/$id');
      return {'success': true, 'data': response.data['data']};
    } on DioException catch (e) {
      return _error(e, 'Gagal memuat detail');
    } catch (e) {
      return {'success': false, 'message': 'Unexpected error: $e'};
    }
  }
}
