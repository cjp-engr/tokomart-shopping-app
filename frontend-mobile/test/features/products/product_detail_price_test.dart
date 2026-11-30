import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toko_mart/features/products/domain/entities/product_entity.dart';
import 'package:toko_mart/keys.dart';

import '../../support/product_detail_harness.dart';
import '../../support/shop_fixtures.dart';

// The sale price on the mobile product page (REQ-PRC-08; TC-609): a discounted product shows the original
// price struck through next to the discounted price. The page works out the price itself, so each test also
// checks it against the price the cart charges for the same product (CartItemEntity.effectivePrice).
void main() {
  final page = ProductDetailHarness();

  setUpAll(ProductDetailHarness.setUpAll);
  setUp(page.setUp);

  // Anything drawn with a line through it.
  Finder struck() => find.byWidgetPredicate((w) => w is Text && w.style?.decoration == TextDecoration.lineThrough);

  bool isStruck(WidgetTester tester, String text) =>
      tester.widget<Text>(find.text(text)).style?.decoration == TextDecoration.lineThrough;

  // The "-20%" badge.
  Finder badge() => find.byWidgetPredicate((w) => w is Text && RegExp(r'^-\d+%$').hasMatch(w.data ?? ''));

  Future<void> choose(WidgetTester tester, String value) async {
    await tester.tap(find.byKey(keys.products.variantValue('Size', value)));
    await tester.pumpAndSettle();
  }

  Future<void> addToCartAndGetPrice(WidgetTester tester) async {
    await tester.tap(find.byKey(keys.products.addToCartButton));
    await tester.pumpAndSettle();
  }

  group('a product with a discount', () {
    testWidgets('shows the percentage, the sale price, the original price struck through, and what you save',
        (tester) async {
      await page.pump(tester, product(id: 'p1', price: 50, discount: 20, stock: 5));

      expect(find.text('-20%'), findsOneWidget);
      expect(find.text('\$40.00'), findsOneWidget);
      expect(find.text('\$50.00'), findsOneWidget);
      expect(isStruck(tester, '\$50.00'), isTrue);
      expect(isStruck(tester, '\$40.00'), isFalse);
      expect(find.text('Save \$10.00'), findsOneWidget);
    });

    testWidgets('the price on the page is the price the cart charges', (tester) async {
      await page.pump(tester, product(id: 'p1', price: 50, discount: 20, stock: 5));

      await addToCartAndGetPrice(tester);

      expect(page.cart.state.items.single.effectivePrice, closeTo(40, 1e-9));
      expect(find.text('\$40.00'), findsOneWidget);
    });

    testWidgets('the percentage is rounded for display, and the price uses the exact discount', (tester) async {
      await page.pump(tester, product(id: 'p1', price: 80, discount: 12.5, stock: 5));

      expect(find.text('-13%'), findsOneWidget);
      expect(find.text('\$70.00'), findsOneWidget);
      expect(find.text('Save \$10.00'), findsOneWidget);
    });
  });

  group('a product without a discount', () {
    for (final discount in <double?>[null, 0]) {
      testWidgets('discount $discount: one plain price, no badge, nothing struck through, no savings line',
          (tester) async {
        await page.pump(tester, product(id: 'p1', price: 50, discount: discount, stock: 5));

        expect(find.text('\$50.00'), findsOneWidget);
        expect(badge(), findsNothing);
        expect(struck(), findsNothing);
        expect(find.textContaining('Save'), findsNothing);
      });
    }
  });

  group('a product with variants', () {
    // Medium is 100 with 10% off, Large is 120 with no discount. The product-level discount is set too, to show it
    // is not used for a product with variants.
    ProductEntity shirt() => product(
          id: 'p1',
          price: 100,
          discount: 50,
          stock: 6,
          variantAttributes: const [
            ProductVariantAttribute(name: 'Size', values: ['M', 'L']),
          ],
          variants: [
            variant(size: 'M', price: 100, discount: 10, stock: 3),
            variant(size: 'L', price: 120, stock: 3),
          ],
        );

    testWidgets('before a variant is chosen: the lowest sale price as "From", nothing struck through', (tester) async {
      await page.pump(tester, shirt());

      expect(find.text('From \$90.00'), findsOneWidget);
      expect(badge(), findsNothing);
      expect(struck(), findsNothing);
    });

    testWidgets('a variant with a discount shows its own percentage, sale price and struck original', (tester) async {
      await page.pump(tester, shirt());

      await choose(tester, 'M');

      expect(find.text('-10%'), findsOneWidget);
      expect(find.text('\$90.00'), findsOneWidget);
      expect(find.text('\$100.00'), findsOneWidget);
      expect(isStruck(tester, '\$100.00'), isTrue);
      expect(find.text('Save \$10.00'), findsOneWidget);
    });

    testWidgets('the variant price on the page is the price the cart charges', (tester) async {
      await page.pump(tester, shirt());
      await choose(tester, 'M');

      await addToCartAndGetPrice(tester);

      expect(page.cart.state.items.single.effectivePrice, closeTo(90, 1e-9));
    });

    testWidgets('a variant without a discount shows a plain price, even though the product has a discount',
        (tester) async {
      await page.pump(tester, shirt());

      await choose(tester, 'L');

      expect(find.text('\$120.00'), findsOneWidget);
      expect(badge(), findsNothing);
      expect(find.text('-50%'), findsNothing);
      expect(struck(), findsNothing);
    });

    testWidgets('switching from a discounted variant to a plain one removes the badge and the strikethrough',
        (tester) async {
      await page.pump(tester, shirt());
      await choose(tester, 'M');
      expect(badge(), findsOneWidget);

      await choose(tester, 'L');

      expect(badge(), findsNothing);
      expect(struck(), findsNothing);
    });
  });
}
