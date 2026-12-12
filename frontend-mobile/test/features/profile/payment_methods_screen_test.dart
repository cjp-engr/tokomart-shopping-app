import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:toko_mart/core/constants/app_strings.dart';
import 'package:toko_mart/core/constants/stripe_error_messages.dart';
import 'package:toko_mart/core/theme/app_theme.dart';
import 'package:toko_mart/features/checkout/bloc/payment_bloc.dart';
import 'package:toko_mart/features/profile/presentation/screens/payment_methods_screen.dart';
import 'package:toko_mart/keys.dart';

import '../../support/load_app_fonts.dart';

class MockDio extends Mock implements Dio {}

/// The saved-cards API in memory: a list of cards, the calls made, and switches to make a call fail.
class FakeCardServer {
  FakeCardServer(this.cards);

  List<Map<String, dynamic>> cards;
  final List<String> calls = [];
  bool failLoad = false;
  bool failDefault = false;
  bool failDelete = false;
  Future<void>? loadGate;
  Future<void>? actionGate;
  // One gate per kind of request, so a test can answer a set-default and a delete at different moments.
  Future<void>? defaultGate;
  Future<void>? deleteGate;

  Map<String, dynamic> card(String id) => cards.firstWhere((c) => c['_id'] == id);

  void install(MockDio dio) {
    const path = '/auth/payment-methods';
    Response<dynamic> ok(dynamic data) =>
        Response<dynamic>(data: data, statusCode: 200, requestOptions: RequestOptions(path: path));
    DioException error() => DioException(requestOptions: RequestOptions(path: path), type: DioExceptionType.connectionError);

    when(() => dio.get(path)).thenAnswer((_) async {
      calls.add('GET');
      if (loadGate != null) await loadGate;
      if (failLoad) throw error();
      return ok({'paymentMethods': cards.map(Map<String, dynamic>.of).toList()});
    });
    when(() => dio.patch(any())).thenAnswer((i) async {
      final url = i.positionalArguments.first as String;
      calls.add('PATCH $url');
      if (actionGate != null) await actionGate;
      if (defaultGate != null) await defaultGate;
      if (failDefault) throw error();
      final id = url.split('/')[3];
      cards = [for (final c in cards) {...c, 'isDefault': c['_id'] == id}];
      return ok({});
    });
    when(() => dio.delete(any())).thenAnswer((i) async {
      final url = i.positionalArguments.first as String;
      calls.add('DELETE $url');
      if (actionGate != null) await actionGate;
      if (deleteGate != null) await deleteGate;
      if (failDelete) throw error();
      final id = url.split('/')[3];
      cards = cards.where((c) => c['_id'] != id).toList();
      return ok({});
    });
  }
}

Map<String, dynamic> cardJson(String id, {String brand = 'visa', String last4 = '4242', int month = 12, int year = 2030, bool isDefault = false}) => {
      '_id': id,
      'stripePaymentMethodId': id,
      'brand': brand,
      'last4': last4,
      'expiryMonth': month,
      'expiryYear': year,
      'isDefault': isDefault,
    };

// The Payment Methods screen in the mobile profile (REQ-PAY-14; TC-175): the saved cards with brand, last four
// digits and expiry, one "Default" label, setting the default, deleting after a confirmation, and the empty and
// failed states. The bloc's own rules are in test/features/checkout/bloc/payment_bloc_test.dart.
void main() {
  late MockDio dio;
  late FakeCardServer server;

  setUpAll(loadAppFonts);

  setUp(() {
    dio = MockDio();
    server = FakeCardServer([
      cardJson('pm_visa', brand: 'visa', last4: '4242', month: 3, year: 2029, isDefault: true),
      cardJson('pm_master', brand: 'mastercard', last4: '5555', month: 11, year: 2031),
    ]);
    server.install(dio);
  });

  Future<void> openScreen(WidgetTester tester, {bool settle = true}) async {
    final bloc = PaymentBloc(apiService: dio);
    addTearDown(bloc.close);
    tester.view.physicalSize = const Size(411, 823);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final router = GoRouter(initialLocation: '/profile/payment-methods', routes: [
      GoRoute(path: '/profile', builder: (_, __) => const Scaffold(body: Text('Profile page'))),
      GoRoute(path: '/profile/payment-methods', builder: (_, __) => const PaymentMethodsScreen()),
    ]);
    await tester.pumpWidget(BlocProvider<PaymentBloc>.value(
      value: bloc,
      child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    ));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  Finder tile(String id) => find.byKey(ValueKey(id));
  Finder inTile(String id, Finder f) => find.descendant(of: tile(id), matching: f);
  Finder buttonWithTooltip(String id, String tooltip) => inTile(
      id, find.byWidgetPredicate((w) => w is IconButton && w.tooltip == tooltip));
  Finder setDefaultButton(String id) => buttonWithTooltip(id, AppStrings.setAsDefault);
  Finder deleteButton(String id) => buttonWithTooltip(id, AppStrings.deleteCard);
  Finder defaultBadge() => find.text(AppStrings.defaultLabel);

  bool enabled(WidgetTester tester, Finder f) => tester.widget<IconButton>(f).onPressed != null;

  Future<void> tapDelete(WidgetTester tester, String id) async {
    await tester.tap(deleteButton(id));
    await tester.pumpAndSettle();
  }

  group('the list of cards', () {
    testWidgets('has the title, and shows each card with its brand, last four digits and expiry', (tester) async {
      await openScreen(tester);

      expect(find.text(AppStrings.paymentMethods), findsOneWidget);
      expect(tile('pm_visa'), findsOneWidget);
      expect(tile('pm_master'), findsOneWidget);
      expect(inTile('pm_visa', find.text('VISA •••• 4242')), findsOneWidget);
      expect(inTile('pm_master', find.text('MASTERCARD •••• 5555')), findsOneWidget);
      expect(inTile('pm_visa', find.text('Expires 03/2029')), findsOneWidget);
      expect(inTile('pm_master', find.text('Expires 11/2031')), findsOneWidget);
    });

    testWidgets('shows a single Default label, on the default card', (tester) async {
      await openScreen(tester);

      expect(defaultBadge(), findsOneWidget);
      expect(inTile('pm_visa', defaultBadge()), findsOneWidget);
      expect(inTile('pm_master', defaultBadge()), findsNothing);
    });

    testWidgets('loads the cards once, and shows a spinner while it waits', (tester) async {
      final gate = Completer<void>();
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
      });
      server.loadGate = gate.future;

      await openScreen(tester, settle: false);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tile('pm_visa'), findsNothing);

      gate.complete();
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tile('pm_visa'), findsOneWidget);
      expect(server.calls.where((c) => c == 'GET'), hasLength(1));
    });

    testWidgets('the back arrow goes to the profile when there is nothing to go back to', (tester) async {
      await openScreen(tester);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      expect(find.text('Profile page'), findsOneWidget);
    });
  });

  group('set as default', () {
    testWidgets('the default card\'s button is off, the other card\'s button is on', (tester) async {
      await openScreen(tester);

      expect(enabled(tester, setDefaultButton('pm_visa')), isFalse);
      expect(enabled(tester, setDefaultButton('pm_master')), isTrue);
    });

    testWidgets('tapping it on the other card makes that card the only default, and says so', (tester) async {
      await openScreen(tester);

      await tester.tap(setDefaultButton('pm_master'));
      await tester.pumpAndSettle();

      expect(server.calls, contains('PATCH /auth/payment-methods/pm_master/default'));
      expect(defaultBadge(), findsOneWidget);
      expect(inTile('pm_master', defaultBadge()), findsOneWidget);
      expect(inTile('pm_visa', defaultBadge()), findsNothing);
      expect(enabled(tester, setDefaultButton('pm_master')), isFalse);
      expect(enabled(tester, setDefaultButton('pm_visa')), isTrue);
      expect(find.text('MASTERCARD •••• 5555 set as default'), findsOneWidget);
    });

    testWidgets('reloads the list from the server after the change', (tester) async {
      await openScreen(tester);

      await tester.tap(setDefaultButton('pm_master'));
      await tester.pumpAndSettle();

      expect(server.calls.where((c) => c == 'GET'), hasLength(2));
    });

    testWidgets('says "set as default" only after the server has answered', (tester) async {
      final gate = Completer<void>();
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
      });
      await openScreen(tester);
      server.actionGate = gate.future;

      await tester.tap(setDefaultButton('pm_master'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('set as default'), findsNothing);

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('MASTERCARD •••• 5555 set as default'), findsOneWidget);
    });

    testWidgets('when the server refuses: the cards stay, the old default stays, and the message says it failed',
        (tester) async {
      await openScreen(tester);
      server.failDefault = true;

      await tester.tap(setDefaultButton('pm_master'));
      await tester.pumpAndSettle();

      expect(find.text(StripeErrorMessages.failedToSetDefaultPaymentMethod), findsOneWidget);
      expect(find.textContaining('set as default'), findsNothing);
      expect(tile('pm_visa'), findsOneWidget);
      expect(tile('pm_master'), findsOneWidget);
      expect(inTile('pm_visa', defaultBadge()), findsOneWidget);
      expect(find.text(AppStrings.failedToLoadPaymentMethods), findsNothing);
      expect(find.text(AppStrings.retry), findsNothing);
    });

    testWidgets('after a refusal, trying again works', (tester) async {
      await openScreen(tester);
      server.failDefault = true;
      await tester.tap(setDefaultButton('pm_master'));
      await tester.pumpAndSettle();
      server.failDefault = false;

      await tester.tap(setDefaultButton('pm_master'));
      await tester.pumpAndSettle();

      expect(inTile('pm_master', defaultBadge()), findsOneWidget);
      expect(find.text('MASTERCARD •••• 5555 set as default'), findsOneWidget);
    });
  });

  group('delete a card', () {
    testWidgets('asks first, naming the card, with Cancel and Delete', (tester) async {
      await openScreen(tester);

      await tapDelete(tester, 'pm_master');

      expect(find.textContaining(AppStrings.deleteCardConfirmation), findsOneWidget);
      expect(find.textContaining('MASTERCARD •••• 5555'), findsWidgets);
      expect(find.byKey(keys.widgets.dialogConfirmButton), findsOneWidget);
      expect(find.byKey(keys.widgets.dialogCancelButton), findsOneWidget);
      expect(server.calls.where((c) => c.startsWith('DELETE')), isEmpty);
    });

    testWidgets('Cancel keeps the card and sends nothing', (tester) async {
      await openScreen(tester);
      await tapDelete(tester, 'pm_master');

      await tester.tap(find.byKey(keys.widgets.dialogCancelButton));
      await tester.pumpAndSettle();

      expect(find.textContaining(AppStrings.deleteCardConfirmation), findsNothing);
      expect(tile('pm_master'), findsOneWidget);
      expect(server.calls.where((c) => c.startsWith('DELETE')), isEmpty);
      expect(find.text(AppStrings.cardDeletedSuccess), findsNothing);
    });

    testWidgets('confirming deletes that card only, and shows "Card deleted successfully"', (tester) async {
      await openScreen(tester);
      await tapDelete(tester, 'pm_master');

      await tester.tap(find.byKey(keys.widgets.dialogConfirmButton));
      await tester.pumpAndSettle();

      expect(server.calls, contains('DELETE /auth/payment-methods/pm_master'));
      expect(server.calls.where((c) => c.startsWith('DELETE')), hasLength(1));
      expect(tile('pm_master'), findsNothing);
      expect(tile('pm_visa'), findsOneWidget);
      expect(find.text(AppStrings.cardDeletedSuccess), findsOneWidget);
    });

    testWidgets('deleting the last card shows the empty state', (tester) async {
      server.cards = [cardJson('pm_visa', isDefault: true)];
      await openScreen(tester);

      await tapDelete(tester, 'pm_visa');
      await tester.tap(find.byKey(keys.widgets.dialogConfirmButton));
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.noSavedCards), findsOneWidget);
      expect(find.text(AppStrings.noSavedCardsDescription), findsOneWidget);
    });

    testWidgets('a default card can be deleted too', (tester) async {
      await openScreen(tester);

      await tapDelete(tester, 'pm_visa');
      await tester.tap(find.byKey(keys.widgets.dialogConfirmButton));
      await tester.pumpAndSettle();

      expect(tile('pm_visa'), findsNothing);
      expect(tile('pm_master'), findsOneWidget);
    });

    testWidgets('says "Card deleted successfully" only after the server has answered', (tester) async {
      final gate = Completer<void>();
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
      });
      await openScreen(tester);
      await tapDelete(tester, 'pm_master');
      server.actionGate = gate.future;

      await tester.tap(find.byKey(keys.widgets.dialogConfirmButton));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(AppStrings.cardDeletedSuccess), findsNothing);

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.cardDeletedSuccess), findsOneWidget);
    });

    testWidgets('when the server refuses: the card stays, and the message says it failed, not that it was deleted',
        (tester) async {
      await openScreen(tester);
      server.failDelete = true;
      await tapDelete(tester, 'pm_master');

      await tester.tap(find.byKey(keys.widgets.dialogConfirmButton));
      await tester.pumpAndSettle();

      expect(find.text(StripeErrorMessages.failedToDeleteCard), findsOneWidget);
      expect(find.text(AppStrings.cardDeletedSuccess), findsNothing);
      expect(tile('pm_master'), findsOneWidget);
      expect(tile('pm_visa'), findsOneWidget);
      expect(find.text(AppStrings.failedToLoadPaymentMethods), findsNothing);
      expect(find.text(AppStrings.retry), findsNothing);
    });

    testWidgets('after a refusal, trying again deletes the card', (tester) async {
      await openScreen(tester);
      server.failDelete = true;
      await tapDelete(tester, 'pm_master');
      await tester.tap(find.byKey(keys.widgets.dialogConfirmButton));
      await tester.pumpAndSettle();
      server.failDelete = false;

      await tapDelete(tester, 'pm_master');
      await tester.tap(find.byKey(keys.widgets.dialogConfirmButton));
      await tester.pumpAndSettle();

      expect(tile('pm_master'), findsNothing);
      expect(find.text(AppStrings.cardDeletedSuccess), findsOneWidget);
    });
  });

  // The screen waits for one answer at a time. With two requests in flight the bloc answers each one with the same
  // "loaded" state, so the first answer used to be shown as the success of the second (here: "Card deleted
  // successfully" while the delete had not been answered). Each request below is answered by its own gate.
  group('overlapping actions', () {
    late Completer<void> defaultAnswer;
    late Completer<void> deleteAnswer;

    Future<void> openWithGates(WidgetTester tester) async {
      defaultAnswer = Completer<void>();
      deleteAnswer = Completer<void>();
      await openScreen(tester);
      // Registered after the bloc's own tear-down, so it runs first: closing the bloc waits for requests that
      // are still unanswered, and a test that fails midway must not leave one waiting for ever.
      addTearDown(() {
        if (!defaultAnswer.isCompleted) defaultAnswer.complete();
        if (!deleteAnswer.isCompleted) deleteAnswer.complete();
      });
      server.defaultGate = defaultAnswer.future;
      server.deleteGate = deleteAnswer.future;
    }

    // Asks to delete a card the way the buyer does, and confirms if the screen lets the dialog open.
    Future<void> tryToDelete(WidgetTester tester, String id) async {
      await tester.tap(deleteButton(id));
      await tester.pumpAndSettle();
      if (find.byKey(keys.widgets.dialogConfirmButton).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(keys.widgets.dialogConfirmButton));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    List<String> sent(String verb) => server.calls.where((c) => c.startsWith(verb)).toList();

    testWidgets('a delete asked for while a set-default is pending is not answered with the set-default result',
        (tester) async {
      await openWithGates(tester);

      await tester.tap(setDefaultButton('pm_master'));
      await tester.pump(const Duration(milliseconds: 100));
      await tryToDelete(tester, 'pm_visa');

      defaultAnswer.complete();
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.cardDeletedSuccess), findsNothing);
      expect(find.text('MASTERCARD •••• 5555 set as default'), findsOneWidget);
      expect(tile('pm_visa'), findsOneWidget);
      expect(sent('DELETE'), isEmpty);
    });

    testWidgets('the buttons are off while an action waits for its answer, and back on after it', (tester) async {
      await openWithGates(tester);

      await tester.tap(setDefaultButton('pm_master'));
      await tester.pump(const Duration(milliseconds: 100));

      expect(enabled(tester, setDefaultButton('pm_master')), isFalse);
      expect(enabled(tester, deleteButton('pm_master')), isFalse);
      expect(enabled(tester, deleteButton('pm_visa')), isFalse);

      defaultAnswer.complete();
      await tester.pumpAndSettle();

      expect(enabled(tester, setDefaultButton('pm_visa')), isTrue);
      expect(enabled(tester, deleteButton('pm_master')), isTrue);
      expect(enabled(tester, deleteButton('pm_visa')), isTrue);
    });

    testWidgets('a second set-default while one is pending sends nothing', (tester) async {
      server.cards = [
        cardJson('pm_visa', isDefault: true),
        cardJson('pm_master', brand: 'mastercard', last4: '5555'),
        cardJson('pm_amex', brand: 'amex', last4: '0005'),
      ];
      await openWithGates(tester);

      await tester.tap(setDefaultButton('pm_master'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(setDefaultButton('pm_amex'));
      await tester.pump(const Duration(milliseconds: 100));

      defaultAnswer.complete();
      await tester.pumpAndSettle();

      expect(sent('PATCH'), ['PATCH /auth/payment-methods/pm_master/default']);
      expect(find.text('MASTERCARD •••• 5555 set as default'), findsOneWidget);
    });

    testWidgets('a refused set-default shows no success for it or for a delete asked for meanwhile, and can be retried',
        (tester) async {
      await openWithGates(tester);
      server.failDefault = true;

      await tester.tap(setDefaultButton('pm_master'));
      await tester.pump(const Duration(milliseconds: 100));
      await tryToDelete(tester, 'pm_visa');
      defaultAnswer.complete();
      await tester.pumpAndSettle();

      expect(find.text(StripeErrorMessages.failedToSetDefaultPaymentMethod), findsOneWidget);
      expect(find.textContaining('set as default'), findsNothing);
      expect(find.text(AppStrings.cardDeletedSuccess), findsNothing);
      expect(tile('pm_visa'), findsOneWidget);
      expect(tile('pm_master'), findsOneWidget);
      expect(inTile('pm_visa', defaultBadge()), findsOneWidget);
      expect(find.text(AppStrings.retry), findsNothing);

      server.failDefault = false;
      await tester.tap(setDefaultButton('pm_master'));
      await tester.pumpAndSettle();

      expect(inTile('pm_master', defaultBadge()), findsOneWidget);
      expect(find.text('MASTERCARD •••• 5555 set as default'), findsOneWidget);
    });

    testWidgets('a set-default asked for while a delete is pending does not make the delete look done, and a refused delete says so',
        (tester) async {
      await openWithGates(tester);
      server.failDelete = true;
      await tapDelete(tester, 'pm_master');
      await tester.tap(find.byKey(keys.widgets.dialogConfirmButton));
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(setDefaultButton('pm_master'));
      await tester.pump(const Duration(milliseconds: 100));
      defaultAnswer.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('set as default'), findsNothing);
      expect(find.text(AppStrings.cardDeletedSuccess), findsNothing);

      deleteAnswer.complete();
      await tester.pumpAndSettle();

      expect(find.text(StripeErrorMessages.failedToDeleteCard), findsOneWidget);
      expect(find.text(AppStrings.cardDeletedSuccess), findsNothing);
      expect(find.textContaining('set as default'), findsNothing);
      expect(tile('pm_master'), findsOneWidget);
      expect(tile('pm_visa'), findsOneWidget);
      expect(sent('PATCH'), isEmpty);
      expect(find.text(AppStrings.retry), findsNothing);

      server.failDelete = false;
      await tapDelete(tester, 'pm_master');
      await tester.tap(find.byKey(keys.widgets.dialogConfirmButton));
      await tester.pumpAndSettle();
      expect(tile('pm_master'), findsNothing);
      expect(find.text(AppStrings.cardDeletedSuccess), findsOneWidget);
    });

    testWidgets('once the first request is answered, the delete gets its own turn and its own message', (tester) async {
      await openWithGates(tester);

      await tester.tap(setDefaultButton('pm_master'));
      await tester.pump(const Duration(milliseconds: 100));
      defaultAnswer.complete();
      await tester.pumpAndSettle();

      await tapDelete(tester, 'pm_visa');
      await tester.tap(find.byKey(keys.widgets.dialogConfirmButton));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(AppStrings.cardDeletedSuccess), findsNothing);
      expect(tile('pm_visa'), findsOneWidget);

      deleteAnswer.complete();
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.cardDeletedSuccess), findsOneWidget);
      expect(tile('pm_visa'), findsNothing);
      expect(tile('pm_master'), findsOneWidget);
    });
  });

  // The bloc answers a refused action with a PaymentFailed state. Two refusals in a row are the same state to
  // BLoC, which drops the second one, so the screen has to see each attempt finish in some other way.
  group('the same refusal twice in a row', () {
    List<String> sent(String verb) => server.calls.where((c) => c.startsWith(verb)).toList();

    void expectButtonsUsable(WidgetTester tester) {
      expect(enabled(tester, setDefaultButton('pm_master')), isTrue);
      expect(enabled(tester, deleteButton('pm_master')), isTrue);
      expect(enabled(tester, deleteButton('pm_visa')), isTrue);
    }

    testWidgets('a set-default refused twice leaves the cards and every button usable, and a later try works',
        (tester) async {
      await openScreen(tester);
      server.failDefault = true;

      await tester.tap(setDefaultButton('pm_master'));
      await tester.pumpAndSettle();
      expect(find.text(StripeErrorMessages.failedToSetDefaultPaymentMethod), findsOneWidget);
      expectButtonsUsable(tester);

      await tester.tap(setDefaultButton('pm_master'));
      await tester.pumpAndSettle();

      expect(sent('PATCH'), hasLength(2));
      expect(find.text(StripeErrorMessages.failedToSetDefaultPaymentMethod), findsOneWidget);
      expect(find.textContaining('set as default'), findsNothing);
      expect(tile('pm_visa'), findsOneWidget);
      expect(tile('pm_master'), findsOneWidget);
      expect(inTile('pm_visa', defaultBadge()), findsOneWidget);
      expect(find.text(AppStrings.retry), findsNothing);
      expectButtonsUsable(tester);

      server.failDefault = false;
      await tester.tap(setDefaultButton('pm_master'));
      await tester.pumpAndSettle();

      expect(sent('PATCH'), hasLength(3));
      expect(inTile('pm_master', defaultBadge()), findsOneWidget);
      expect(find.text('MASTERCARD •••• 5555 set as default'), findsOneWidget);
    });

    testWidgets('a delete refused twice leaves the cards and every button usable, and a later try works',
        (tester) async {
      await openScreen(tester);
      server.failDelete = true;

      await tapDelete(tester, 'pm_master');
      await tester.tap(find.byKey(keys.widgets.dialogConfirmButton));
      await tester.pumpAndSettle();
      expect(find.text(StripeErrorMessages.failedToDeleteCard), findsOneWidget);
      expectButtonsUsable(tester);

      await tapDelete(tester, 'pm_master');
      await tester.tap(find.byKey(keys.widgets.dialogConfirmButton));
      await tester.pumpAndSettle();

      expect(sent('DELETE'), hasLength(2));
      expect(find.text(StripeErrorMessages.failedToDeleteCard), findsOneWidget);
      expect(find.text(AppStrings.cardDeletedSuccess), findsNothing);
      expect(tile('pm_visa'), findsOneWidget);
      expect(tile('pm_master'), findsOneWidget);
      expect(find.text(AppStrings.retry), findsNothing);
      expectButtonsUsable(tester);

      server.failDelete = false;
      await tapDelete(tester, 'pm_master');
      await tester.tap(find.byKey(keys.widgets.dialogConfirmButton));
      await tester.pumpAndSettle();

      expect(sent('DELETE'), hasLength(3));
      expect(tile('pm_master'), findsNothing);
      expect(find.text(AppStrings.cardDeletedSuccess), findsOneWidget);
    });

    testWidgets('a refused set-default followed by a refused delete is told apart, and both leave the buttons usable',
        (tester) async {
      await openScreen(tester);
      server.failDefault = true;
      server.failDelete = true;

      await tester.tap(setDefaultButton('pm_master'));
      await tester.pumpAndSettle();
      expect(find.text(StripeErrorMessages.failedToSetDefaultPaymentMethod), findsOneWidget);

      await tapDelete(tester, 'pm_master');
      await tester.tap(find.byKey(keys.widgets.dialogConfirmButton));
      await tester.pumpAndSettle();

      expect(find.text(StripeErrorMessages.failedToDeleteCard), findsOneWidget);
      expectButtonsUsable(tester);
    });
  });

  group('no cards, and a failed load', () {
    testWidgets('with no saved cards: "No saved cards" and the hint, no list', (tester) async {
      server.cards = [];
      await openScreen(tester);

      expect(find.text(AppStrings.noSavedCards), findsOneWidget);
      expect(find.text(AppStrings.noSavedCardsDescription), findsOneWidget);
      expect(find.byType(ListView), findsNothing);
      expect(defaultBadge(), findsNothing);
    });

    testWidgets('a failed load shows the message and Retry, and no cards', (tester) async {
      server.failLoad = true;
      await openScreen(tester);

      expect(find.text(AppStrings.failedToLoadPaymentMethods), findsOneWidget);
      expect(find.text(AppStrings.retry), findsOneWidget);
      expect(tile('pm_visa'), findsNothing);
      expect(find.text(AppStrings.noSavedCards), findsNothing);
    });

    testWidgets('Retry asks the server again, and shows the cards when it works', (tester) async {
      server.failLoad = true;
      await openScreen(tester);
      server.failLoad = false;

      await tester.tap(find.text(AppStrings.retry));
      await tester.pumpAndSettle();

      expect(server.calls.where((c) => c == 'GET'), hasLength(2));
      expect(tile('pm_visa'), findsOneWidget);
      expect(find.text(AppStrings.failedToLoadPaymentMethods), findsNothing);
    });
  });
}
