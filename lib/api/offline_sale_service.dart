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

  static Future<Map<String, dynamic>> _get(String path,
      Map<String, dynamic> query, String fallback) async {
    try {
      final response = await ApiClient.dio
          .get('/offline-sales/$path', queryParameters: query);
      return {'success': true, 'data': response.data['data']};
    } on DioException catch (e) {
      return _error(e, fallback);
    } catch (e) {
      return {'success': false, 'message': 'Unexpected error: $e'};
    }
  }

  static Map<String, dynamic> _filterQuery(Map<String, String> filters) => {
        for (final e in filters.entries)
          if (e.value.isNotEmpty) e.key: e.value,
      };

  /// Barang yang punya stok di gudang besar / kecil: data = list {model_id,
  /// color_id, size_id, label, big_pieces, small_pieces}. [filters] memakai
  /// kunci model_id / color_id / size_id.
  static Future<Map<String, dynamic>> items(String search,
          [Map<String, String> filters = const {}]) =>
      _get(
          'items',
          {
            if (search.trim().isNotEmpty) 'search': search.trim(),
            ..._filterQuery(filters),
          },
          'Gagal memuat barang');

  /// Pilihan filter Model / Warna / Ukuran yang masih punya stok dengan filter
  /// lain yang sedang aktif: data = {models, colors, sizes}, tiap isi {id, name}.
  static Future<Map<String, dynamic>> itemFilters(
          [Map<String, String> filters = const {}]) =>
      _get('item-filters', _filterQuery(filters), 'Gagal memuat filter');

  /// Rak yang menyimpan satu barang: data = list {rack_id, code, name, type,
  /// pieces}.
  static Future<Map<String, dynamic>> racks(
          String modelId, String colorId, String sizeId) =>
      _get('racks',
          {'model_id': modelId, 'color_id': colorId, 'size_id': sizeId},
          'Gagal memuat rak');

  /// QR rak -> data['rack'] (id, code, name, warehouse, type BESAR|KECIL) dan
  /// data['items'] (stok rak gudang besar per model/warna/ukuran).
  static Future<Map<String, dynamic>> validateRack(String code) =>
      _post('validate-rack', {'code': code}, 'Rak tidak valid');

  /// Barcode lusinan (rak gudang besar) atau satuan (rak gudang kecil).
  static Future<Map<String, dynamic>> validateBarcode(
          String barcode, String rackId) =>
      _post('validate-barcode', {'barcode': barcode, 'rack_id': rackId},
          'Barcode tidak valid');

  /// [items]: {rack_id, barcode, model_id, color_id, size_id} per pcs rak kecil,
  /// atau {rack_id, dozens, model_id, color_id, size_id} untuk rak besar.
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
