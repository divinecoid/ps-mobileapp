import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class AppStorage {
  static const _storage = FlutterSecureStorage();

  /// Data lama bisa tidak terbaca, mis. dipulihkan dari backup Android setelah
  /// install ulang sementara kunci enkripsinya tidak ikut. Hapus semuanya agar
  /// aplikasi kembali ke halaman login, bukan berhenti di loading.
  static Future<String?> _read(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (e) {
      print('⚠️ Secure storage tidak terbaca, dihapus: $e');
      try {
        await _storage.deleteAll();
      } catch (e) {
        print('⚠️ Secure storage gagal dihapus: $e');
      }
      return null;
    }
  }

  static Future<void> setAccessToken(String token) =>
      _storage.write(key: "access_token", value: token);

  static Future<void> setRefreshToken(String token) =>
      _storage.write(key: "refresh_token", value: token);

  static Future<String?> getAccessToken() => _read("access_token");

  static Future<String?> getRefreshToken() => _read("refresh_token");

  static Future<void> setUserId(String id) => _storage.write(key: "user_id", value: id);

  static Future<void> setUserName(String name) =>
      _storage.write(key: "user_name", value: name);

  static Future<String?> getUserId() => _read("user_id");

  static Future<String?> getUserName() => _read("user_name");

  static Future<void> clear() async {
    // Jangan hapus pilihan server (server_env).
    for (final k in ['access_token', 'refresh_token', 'user_id', 'user_name']) {
      await _storage.delete(key: k);
    }
  }
}
