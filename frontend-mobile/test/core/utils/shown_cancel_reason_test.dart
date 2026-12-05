import 'package:flutter_test/flutter_test.dart';
import 'package:toko_mart/core/utils/order_payment_notice.dart';

// The cancel reason a buyer is shown (REQ-CAN-07 on the web; same rule as `shownCancelReason` in
// frontend/src/utils/orderPayment.ts). The server stores one of four internal codes when nobody typed a
// reason, and those are not for people to read.
void main() {
  group('internal codes are not shown', () {
    for (final code in ['buyer_cancelled', 'seller_cancelled', 'seller_acceptance_timeout', 'authorization_expired']) {
      test(code, () => expect(shownCancelReason(code), isNull));
    }
  });

  group('what a person wrote is shown as it is', () {
    test('a reason typed by the buyer', () => expect(shownCancelReason('Ordered by mistake'), 'Ordered by mistake'));
    test('a reason typed by the seller', () => expect(shownCancelReason('Out of stock'), 'Out of stock'));
    test('a text that only contains a code is still shown', () {
      expect(shownCancelReason('seller_cancelled by phone'), 'seller_cancelled by phone');
    });
  });

  group('no reason', () {
    test('null', () => expect(shownCancelReason(null), isNull));
    test('empty text', () => expect(shownCancelReason(''), isNull));
  });
}
