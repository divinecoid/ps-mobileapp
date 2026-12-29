import 'package:flutter_test/flutter_test.dart';
import 'package:ps_mobileapp_main/models/scanned_barcode.dart';

void main() {
  final scanned = ScannedBarcode.fromBarcode(
      'CMT|20261229032532|WPE 06 ( PENDEK )|PUTIH|L|P|1')!;

  test('extra or missing spaces and case do not reject the right item', () {
    expect(scanned.matchesVariant('WPE 06  ( PENDEK )', 'Putih', 'L'), isTrue);
    expect(scanned.matchesVariant('wpe 06 (pendek)', ' PUTIH ', 'l'), isTrue);
    expect(
        scanned.matchesVariant('WPE 06\u00A0( PENDEK )', 'Putih', 'L'), isTrue);
  });

  test('a different item is still rejected', () {
    expect(scanned.matchesVariant('WPE 05 ( PENDEK )', 'Putih', 'L'), isFalse);
    expect(scanned.matchesVariant('WPE 06 ( PENDEK )', 'Hitam', 'L'), isFalse);
    expect(scanned.matchesVariant('WPE 06 ( PENDEK )', 'Putih', 'XL'), isFalse);
  });
}
