import 'package:flutter_test/flutter_test.dart';
import 'package:toko_mart/features/cart/domain/cart_selection.dart';

import '../../support/shop_fixtures.dart';

// Which cart lines are selected for checkout (REQ-CART-05). A line is a product, or one variant of a
// product, so the selection is kept by line key and not by product id.
void main() {
  final plainA = cartLine(p: product(id: 'a'));
  final plainB = cartLine(p: product(id: 'b'));
  final aMedium = cartLine(p: product(id: 'a', stock: 0), v: variant(size: 'M'));
  final aLarge = cartLine(p: product(id: 'a', stock: 0), v: variant(size: 'L'));

  group('the line key', () {
    test('a plain line is keyed by its product id', () {
      expect(plainA.lineKey, 'a');
    });

    test('a variant line adds the variant label', () {
      expect(aMedium.lineKey, 'a|Size: M');
    });

    test('two variants of one product have different keys, and neither equals the plain product key', () {
      expect({plainA.lineKey, aMedium.lineKey, aLarge.lineKey}, hasLength(3));
    });
  });

  group('the lines that go to checkout', () {
    final all = [plainA, plainB, aMedium, aLarge];

    test('only the lines whose key is selected', () {
      expect(linesForCheckout(all, {'b', 'a|Size: L'}), [plainB, aLarge]);
    });

    test('one variant selected leaves the other variant and the plain line out', () {
      expect(linesForCheckout(all, {aMedium.lineKey}), [aMedium]);
    });

    test('keeps the order of the cart', () {
      expect(linesForCheckout(all, {aLarge.lineKey, plainA.lineKey}), [plainA, aLarge]);
    });

    test('an empty selection means the whole cart, as checkout has always treated it', () {
      expect(linesForCheckout(all, const {}), all);
    });

    test('a key that is no longer in the cart is ignored', () {
      expect(linesForCheckout(all, {'gone', 'b'}), [plainB]);
    });
  });
}
