import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:toko_mart/core/constants/app_strings.dart';
import 'package:toko_mart/core/theme/app_theme.dart';
import 'package:toko_mart/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:toko_mart/features/auth/presentation/bloc/auth_event.dart';
import 'package:toko_mart/features/auth/presentation/bloc/auth_state.dart';
import 'package:toko_mart/features/orders/data/models/order_model.dart';
import 'package:toko_mart/features/orders/presentation/bloc/order_bloc.dart';
import 'package:toko_mart/features/orders/presentation/bloc/order_event.dart';
import 'package:toko_mart/features/orders/presentation/bloc/order_state.dart';
import 'package:toko_mart/features/orders/presentation/screens/order_detail_screen.dart';
import 'package:toko_mart/features/orders/presentation/screens/orders_screen.dart';
import 'package:toko_mart/features/refunds/data/refund_api.dart';
import 'package:toko_mart/keys.dart';

import '../../support/load_app_fonts.dart';

class MockOrderBloc extends MockBloc<OrderEvent, OrderState> implements OrderBloc {}

class MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

class MockRefundApi extends Mock implements RefundApi {}

// An order the seller never accepted, after the deadline scanner cancelled it (REQ-PAY-04; TC-401 on mobile):
// the buyer sees "Reservation released" on the order, it is under Cancelled and not under Pending. The words
// of every payment notice are in test/core/utils/order_payment_notice_test.dart and the card's layout in
// order_payment_notice_card_test.dart; this file checks that the order screens put the right notice on screen.
void main() {
  late MockOrderBloc orders;
  late MockAuthBloc auth;
  late MockRefundApi refunds;

  setUpAll(loadAppFonts);

  setUp(() {
    orders = MockOrderBloc();
    auth = MockAuthBloc();
    refunds = MockRefundApi();
    when(() => auth.state).thenReturn(const AuthState());
  });

  /// What the server stores after the scanner cancelled an unaccepted card order: cancelled by the system, the
  /// internal reason code, and the hold released.
  OrderModel expired({
    String id = 'exp1',
    String paymentStatus = 'released',
    String cancelledByRole = 'system',
    String cancelReason = 'seller_acceptance_timeout',
  }) =>
      OrderModel.fromJson({
        '_id': id,
        'status': 'cancelled',
        'paymentFlowVersion': 'manual_capture',
        'paymentType': 'credit-card',
        'paymentStatus': paymentStatus,
        'cancelledByRole': cancelledByRole,
        'cancelReason': cancelReason,
        'subtotal': 20,
        'total': 29.99,
        'createdAt': '2026-10-17T00:00:00.000Z',
        'placedAt': '2026-10-17T00:00:00.000Z',
        'acceptBy': '2026-10-18T00:00:00.000Z',
        'items': [
          {'_id': 'line-$id', 'product': 'p-$id', 'productName': 'Desk Lamp', 'productPrice': 20, 'quantity': 1}
        ],
      });

  OrderModel waiting() => OrderModel.fromJson(const {
        '_id': 'wait1',
        'status': 'pending',
        'paymentFlowVersion': 'manual_capture',
        'paymentType': 'credit-card',
        'paymentStatus': 'authorized',
        'subtotal': 20,
        'total': 29.99,
        'createdAt': '2026-10-17T00:00:00.000Z',
        'placedAt': '2026-10-17T00:00:00.000Z',
        'acceptBy': '2026-10-18T00:00:00.000Z',
        'items': [
          {'_id': 'line-w', 'product': 'p-w', 'productName': 'Waiting Mug', 'productPrice': 20, 'quantity': 1}
        ],
      });

  void givenOrders(List<OrderModel> list) {
    when(() => orders.state).thenReturn(OrderState(status: OrderStatus.success, orders: list));
  }

  Future<void> pumpApp(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(411, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: RepositoryProvider<RefundApi>.value(
        value: refunds,
        child: MultiBlocProvider(
          providers: [
            BlocProvider<OrderBloc>.value(value: orders),
            BlocProvider<AuthBloc>.value(value: auth),
          ],
          child: screen,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Finder tab(String label) => find.descendant(of: find.byType(TabBar), matching: find.text(label));

  Finder noticeTitle(String title) => find.byKey(keys.orders.paymentNoticeTitle(title));

  group('the order detail screen', () {
    testWidgets('an expired order shows the notice "Reservation released" with its explanation', (tester) async {
      givenOrders([expired()]);

      await pumpApp(tester, const OrderDetailScreen(orderId: 'exp1'));

      expect(noticeTitle('Reservation released'), findsOneWidget);
      expect(find.text('The payment reservation was released. You were not charged.'), findsOneWidget);
    });

    testWidgets('the order is shown as cancelled, with no reservation, charge or acceptance deadline text',
        (tester) async {
      givenOrders([expired()]);

      await pumpApp(tester, const OrderDetailScreen(orderId: 'exp1'));

      expect(find.text(AppStrings.orderCancelledNotice), findsOneWidget);
      expect(noticeTitle('Payment reserved'), findsNothing);
      expect(noticeTitle('Payment charged'), findsNothing);
      expect(find.textContaining('The seller has until'), findsNothing);
    });

    testWidgets('while the hold is still being released the notice says "Releasing reservation"', (tester) async {
      givenOrders([expired(paymentStatus: 'release_pending')]);

      await pumpApp(tester, const OrderDetailScreen(orderId: 'exp1'));

      expect(noticeTitle('Releasing reservation'), findsOneWidget);
      expect(noticeTitle('Reservation released'), findsNothing);
    });

    testWidgets('an order still waiting for the seller shows "Payment reserved" and the deadline, not the release',
        (tester) async {
      givenOrders([waiting()]);

      await pumpApp(tester, const OrderDetailScreen(orderId: 'wait1'));

      expect(noticeTitle('Payment reserved'), findsOneWidget);
      expect(find.textContaining('The seller has until'), findsOneWidget);
      expect(noticeTitle('Reservation released'), findsNothing);
    });

    testWidgets('a cancelled order from the old checkout flow shows no payment notice', (tester) async {
      final legacy = OrderModel.fromJson(const {
        '_id': 'old1',
        'status': 'cancelled',
        'paymentType': 'credit-card',
        'paymentStatus': 'released',
        'subtotal': 20,
        'total': 29.99,
        'createdAt': '2026-10-17T00:00:00.000Z',
        'items': [
          {'_id': 'line-o', 'product': 'p-o', 'productName': 'Old Mug', 'productPrice': 20, 'quantity': 1}
        ],
      });
      givenOrders([legacy]);

      await pumpApp(tester, const OrderDetailScreen(orderId: 'old1'));

      expect(noticeTitle('Reservation released'), findsNothing);
    });

    // The cancelled box does not print the internal reason code (the web hides it too).
    testWidgets('a reason a person wrote is still shown', (tester) async {
      givenOrders([expired(cancelledByRole: 'seller', cancelReason: 'Out of stock')]);

      await pumpApp(tester, const OrderDetailScreen(orderId: 'exp1'));

      expect(find.text('Reason: Out of stock'), findsOneWidget);
    });

    testWidgets('the buyer is not shown the internal reason code', (tester) async {
      givenOrders([expired()]);

      await pumpApp(tester, const OrderDetailScreen(orderId: 'exp1'));

      expect(find.textContaining('seller_acceptance_timeout'), findsNothing);
    });
  });

  group('the My Orders list', () {
    Future<void> pumpList(WidgetTester tester) => pumpApp(tester, const OrdersScreen());

    testWidgets('the expired order is under Cancelled, with the label "Reservation released"', (tester) async {
      givenOrders([expired(), waiting()]);
      await pumpList(tester);

      await tester.ensureVisible(tab('Cancelled'));
      await tester.tap(tab('Cancelled'));
      await tester.pumpAndSettle();

      expect(find.text('Desk Lamp'), findsOneWidget);
      expect(find.text('Reservation released'), findsOneWidget);
      expect(find.text('Waiting Mug'), findsNothing);
    });

    testWidgets('a reason a person wrote is still shown on the card', (tester) async {
      givenOrders([expired(cancelledByRole: 'seller', cancelReason: 'Out of stock')]);
      await pumpList(tester);

      await tester.ensureVisible(tab('Cancelled'));
      await tester.tap(tab('Cancelled'));
      await tester.pumpAndSettle();

      expect(find.text('Reason: Out of stock'), findsOneWidget);
    });

    testWidgets('the expired order card does not show the internal reason code', (tester) async {
      givenOrders([expired()]);
      await pumpList(tester);

      await tester.ensureVisible(tab('Cancelled'));
      await tester.tap(tab('Cancelled'));
      await tester.pumpAndSettle();

      expect(find.textContaining('seller_acceptance_timeout'), findsNothing);
    });

    testWidgets('the expired order is not listed under Pending, where the waiting order is', (tester) async {
      givenOrders([expired(), waiting()]);
      await pumpList(tester);

      await tester.tap(tab('Pending'));
      await tester.pumpAndSettle();

      expect(find.text('Waiting Mug'), findsOneWidget);
      expect(find.text('Desk Lamp'), findsNothing);
      expect(find.text('Reservation released'), findsNothing);
    });
  });
}
