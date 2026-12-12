import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum ServerEnv {
  production('Production', 'ps.divine.co.id', 'https://ps-be.divine.co.id'),
  testing('Testing', 'ps-test.divine.co.id', 'https://ps-be-test.divine.co.id');

  const ServerEnv(this.label, this.host, this.baseUrl);

  final String label;
  final String host;
  final String baseUrl;

  String get apiUrl => '$baseUrl/api';
}

/// Pilihan server backend. Disimpan terpisah dari token supaya tetap ada
/// setelah logout (AppStorage.clear tidak menghapus key ini).
class ServerConfig {
  static const _storage = FlutterSecureStorage();
  static const _key = 'server_env';

  /// null = belum pernah dipilih, pakai API_URL dari .env.
  static ServerEnv? current;

  static Future<void> load() async {
    try {
      final v = await _storage.read(key: _key);
      current = ServerEnv.values.where((e) => e.name == v).firstOrNull;
    } catch (_) {
      current = null;
    }
  }

  static Future<void> save(ServerEnv env) async {
    current = env;
    await _storage.write(key: _key, value: env.name);
  }

  /// URL API (berakhiran /api) untuk server terpilih, atau fallback .env.
  static String get apiUrl {
    final env = current;
    if (env != null) return env.apiUrl;
    final apiUrl = dotenv.env['API_URL'];
    if (apiUrl != null && apiUrl.isNotEmpty) {
      return apiUrl.endsWith('/api')
          ? apiUrl
          : (apiUrl.endsWith('/') ? '${apiUrl}api' : '$apiUrl/api');
    }
    final base = dotenv.env['VITE_APP_BASE_URL'];
    if (base != null && base.isNotEmpty) {
      return base.endsWith('/') ? '${base}api' : '$base/api';
    }
    return 'http://localhost:8000/api';
  }

  /// Server yang sedang aktif, untuk menandai pilihan di UI.
  static ServerEnv get active =>
      current ??
      (apiUrl == ServerEnv.testing.apiUrl
          ? ServerEnv.testing
          : ServerEnv.production);
}
