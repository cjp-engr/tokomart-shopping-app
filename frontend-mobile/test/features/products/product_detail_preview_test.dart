import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toko_mart/core/constants/app_strings.dart';
import 'package:toko_mart/features/products/domain/entities/product_entity.dart';
import 'package:toko_mart/keys.dart';

import '../../support/product_detail_harness.dart';
import '../../support/shop_fixtures.dart';

// A seller looking at their own product on the mobile product page (REQ-SEL-07; TC-094). They see an Edit
// button and no buying controls. Opening the page with "?hideEdit=1" (the router turns that into
// hideEditButton) drops the Edit button, and the eye icon in the app bar previews the page as a buyer.
// A seller can never buy their own product, so Add to cart and Buy now stay off in every view.
void main() {
  final page = ProductDetailHarness();

  setUpAll(ProductDetailHarness.setUpAll);
  setUp(page.setUp);

  // The product belongs to seller s1 (the fixture default).
  final owner = user(id: 's1', role: 'seller');
  final otherSeller = user(id: 's2', role: 'seller');
  final buyer = user(id: 'u1', role: 'buyer');

  ProductEntity lamp() => product(id: 'p1', name: 'Lamp', price: 20, stock: 5);

  Finder editButton() => find.text(AppStrings.editProduct);
  Finder quantityLabel() => find.text(AppStrings.quantity);
  Finder previewIcon() => find.byIcon(Icons.visibility_outlined);
  Finder exitPreviewIcon() => find.byIcon(Icons.visibility_off_outlined);
  Finder addToCartButton() => find.byKey(keys.products.addToCartButton);

  group('the owner opens their product from the dashboard', () {
    testWidgets('sees an Edit button, and no quantity or buying controls', (tester) async {
      await page.pump(tester, lamp(), viewer: owner);

      expect(editButton(), findsOneWidget);
      expect(quantityLabel(), findsNothing);
      expect(addToCartButton(), findsNothing);
      expect(find.text(AppStrings.productDetails), findsOneWidget);
    });

    testWidgets('tapping Edit opens the edit page for that product', (tester) async {
      await page.pump(tester, lamp(), viewer: owner);

      await tester.tap(editButton());
      await tester.pumpAndSettle();

      expect(find.text('Edit page'), findsOneWidget);
    });
  });

  group('opened with ?hideEdit=1 (TC-094)', () {
    testWidgets('the Edit button is gone', (tester) async {
      await page.pump(tester, lamp(), viewer: owner, hideEditButton: true);

      expect(editButton(), findsNothing);
    });

    testWidgets('Add to cart and Buy now are shown but off, because it is the seller\'s own product', (tester) async {
      await page.pump(tester, lamp(), viewer: owner, hideEditButton: true);

      expect(addToCartButton(), findsOneWidget);
      expect(addToCart(tester).onPressed, isNull);
      expect(buyNow(tester).onPressed, isNull);
    });

    testWidgets('the quantity and options are still hidden until the seller turns on the preview', (tester) async {
      await page.pump(tester, lamp(), viewer: owner, hideEditButton: true);

      expect(quantityLabel(), findsNothing);
    });
  });

  group('the eye icon: preview as a buyer', () {
    testWidgets('turning it on changes the title and shows the quantity the buyer would see', (tester) async {
      await page.pump(tester, lamp(), viewer: owner);

      await tester.tap(previewIcon());
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.previewAsBuyer), findsOneWidget);
      expect(find.text(AppStrings.productDetails), findsNothing);
      expect(quantityLabel(), findsOneWidget);
      expect(exitPreviewIcon(), findsOneWidget);
    });

    testWidgets('in the preview the Edit button is replaced by the buyer bar, still switched off', (tester) async {
      await page.pump(tester, lamp(), viewer: owner);

      await tester.tap(previewIcon());
      await tester.pumpAndSettle();

      expect(editButton(), findsNothing);
      expect(addToCart(tester).onPressed, isNull);
      expect(buyNow(tester).onPressed, isNull);
    });

    testWidgets('pressing the off Add to cart in the preview adds nothing', (tester) async {
      await page.pump(tester, lamp(), viewer: owner);
      await tester.tap(previewIcon());
      await tester.pumpAndSettle();

      await tester.tap(addToCartButton(), warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(page.cart.state.items, isEmpty);
      expect(cartBadge(), findsNothing);
    });

    testWidgets('turning it off again brings back the Edit button and hides the quantity', (tester) async {
      await page.pump(tester, lamp(), viewer: owner);
      await tester.tap(previewIcon());
      await tester.pumpAndSettle();

      await tester.tap(exitPreviewIcon());
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.productDetails), findsOneWidget);
      expect(editButton(), findsOneWidget);
      expect(quantityLabel(), findsNothing);
    });

    testWidgets('a product with options shows its option buttons in the preview, and not before', (tester) async {
      final shirt = product(
        id: 'p1',
        stock: 6,
        variantAttributes: const [
          ProductVariantAttribute(name: 'Size', values: ['M', 'L']),
        ],
        variants: [variant(size: 'M', stock: 3), variant(size: 'L', stock: 3)],
      );
      await page.pump(tester, shirt, viewer: owner);
      expect(find.byKey(keys.products.variantValue('Size', 'M')), findsNothing);

      await tester.tap(previewIcon());
      await tester.pumpAndSettle();

      expect(find.byKey(keys.products.variantValue('Size', 'M')), findsOneWidget);
      expect(find.byKey(keys.products.variantValue('Size', 'L')), findsOneWidget);
    });
  });

  group('everyone else', () {
    testWidgets('a buyer sees no eye icon and no Edit button, and can add to cart', (tester) async {
      await page.pump(tester, lamp(), viewer: buyer);

      expect(previewIcon(), findsNothing);
      expect(editButton(), findsNothing);
      expect(quantityLabel(), findsOneWidget);
      expect(addToCart(tester).onPressed, isNotNull);
    });

    testWidgets('another seller sees someone else\'s product as a buyer would, with the buying controls on',
        (tester) async {
      await page.pump(tester, lamp(), viewer: otherSeller);

      expect(previewIcon(), findsNothing);
      expect(editButton(), findsNothing);
      expect(addToCart(tester).onPressed, isNotNull);
    });
  });
}
