import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ps_mobileapp_main/utils/secure_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final calls = <String>[];

  void mockStorage(Future<Object?> Function(MethodCall call) handler) {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) {
      calls.add(call.method);
      return handler(call);
    });
  }

  test('returns the stored token when it is readable', () async {
    mockStorage((call) async => 'abc');

    expect(await AppStorage.getAccessToken(), 'abc');
    expect(calls, ['read']);
  });

  test('unreadable data is wiped and treated as logged out', () async {
    mockStorage((call) async {
      if (call.method == 'read') {
        throw PlatformException(code: 'Exception encountered', message: 'read');
      }
      return null;
    });

    expect(await AppStorage.getAccessToken(), isNull);
    expect(calls, ['read', 'deleteAll']);
  });

  test('still treated as logged out when wiping fails too', () async {
    mockStorage((call) async => throw PlatformException(code: 'Exception encountered'));

    expect(await AppStorage.getAccessToken(), isNull);
  });
}
