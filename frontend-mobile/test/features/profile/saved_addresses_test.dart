import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:toko_mart/core/constants/app_strings.dart';
import 'package:toko_mart/core/theme/app_theme.dart';
import 'package:toko_mart/core/theme/theme_cubit.dart';
import 'package:toko_mart/features/auth/domain/entities/user_entity.dart';
import 'package:toko_mart/features/auth/domain/repositories/auth_repository.dart';
import 'package:toko_mart/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:toko_mart/features/auth/presentation/bloc/auth_event.dart';
import 'package:toko_mart/features/profile/presentation/screens/profile_screen.dart';
import 'package:toko_mart/keys.dart';
import 'package:toko_mart/shared/services/storage_service.dart';
import 'package:toko_mart/shared/widgets/app_text_field.dart';

import '../../support/load_app_fonts.dart';
import '../../support/shop_fixtures.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

class MockStorage extends Mock implements StorageService {}

SavedAddressEntity addr(
  String id, {
  String label = 'Home',
  String street = '12 Rizal St',
  String city = 'Manila',
  String state = 'NCR',
  String zip = '1000',
  bool isDefault = false,
}) =>
    SavedAddressEntity(
      id: id,
      label: label,
      street: street,
      city: city,
      state: state,
      zipCode: zip,
      country: '',
      isDefault: isDefault,
    );

/// The saved-address API in memory. It records what the app sent.
class FakeAddressServer {
  FakeAddressServer(this.addresses);

  List<SavedAddressEntity> addresses;
  final List<Map<String, dynamic>> added = [];
  final List<({String id, Map<String, dynamic> data})> edited = [];
  final List<String> deleted = [];
  final List<String> madeDefault = [];
  int _next = 1;

  SavedAddressEntity _from(String id, Map<String, dynamic> d, {required bool isDefault}) => SavedAddressEntity(
        id: id,
        label: d['label'] as String,
        street: d['street'] as String,
        city: d['city'] as String,
        state: d['state'] as String,
        zipCode: d['zipCode'] as String,
        country: d['country'] as String,
        isDefault: isDefault,
      );

  void install(MockAuthRepository repo, UserEntity Function() signedIn) {
    when(() => repo.login(any(), any())).thenAnswer((_) async => (user: signedIn().copyWith(savedAddresses: addresses), token: 'jwt'));
    when(() => repo.addSavedAddress(any())).thenAnswer((i) async {
      final data = i.positionalArguments.first as Map<String, dynamic>;
      added.add(data);
      addresses = [...addresses, _from('new${_next++}', data, isDefault: addresses.isEmpty)];
      return addresses;
    });
    when(() => repo.editSavedAddress(any(), any())).thenAnswer((i) async {
      final id = i.positionalArguments[0] as String;
      final data = i.positionalArguments[1] as Map<String, dynamic>;
      edited.add((id: id, data: data));
      addresses = [for (final a in addresses) a.id == id ? _from(id, data, isDefault: a.isDefault) : a];
      return addresses;
    });
    when(() => repo.deleteSavedAddress(any())).thenAnswer((i) async {
      final id = i.positionalArguments.first as String;
      deleted.add(id);
      addresses = addresses.where((a) => a.id != id).toList();
      return addresses;
    });
    when(() => repo.setDefaultAddress(any())).thenAnswer((i) async {
      final id = i.positionalArguments.first as String;
      madeDefault.add(id);
      addresses = [
        for (final a in addresses) addr(a.id, label: a.label, street: a.street, city: a.city, state: a.state, zip: a.zipCode, isDefault: a.id == id)
      ];
      return addresses;
    });
  }
}

// The saved addresses on the mobile profile screen (REQ-PRF-04; TC-172 profile side, TC-173, TC-174): the list
// with its Default label, adding, editing and deleting an address after a confirmation. The "save this address"
// switch on the checkout screen (the other half of TC-172) is not covered here.
void main() {
  late MockAuthRepository repo;
  late FakeAddressServer server;

  setUpAll(() async {
    await loadAppFonts();
  });

  setUp(() {
    repo = MockAuthRepository();
    server = FakeAddressServer([
      addr('a1', label: 'Home', street: '12 Rizal St', city: 'Manila', state: 'NCR', zip: '1000', isDefault: true),
      addr('a2', label: 'Office', street: '8 Ayala Ave', city: 'Makati', state: '', zip: '1226'),
    ]);
    server.install(repo, () => user());
  });

  Future<void> openProfile(WidgetTester tester, {List<SavedAddressEntity>? addresses}) async {
    if (addresses != null) server.addresses = addresses;
    final storage = MockStorage();
    final auth = AuthBloc(repo, storage);
    final theme = ThemeCubit();
    addTearDown(auth.close);
    addTearDown(theme.close);
    auth.add(AuthLoginRequested(email: 'ana@example.com', password: 'Secret123'));

    tester.view.physicalSize = const Size(411, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, __) => const ProfileScreen())]);
    await tester.pumpWidget(MultiBlocProvider(
      providers: [BlocProvider<AuthBloc>.value(value: auth), BlocProvider<ThemeCubit>.value(value: theme)],
      child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    ));
    await tester.pumpAndSettle();
  }

  Finder row(String label) => find.ancestor(of: find.text(label), matching: find.byType(Row)).first;
  Finder inSheet(Finder f) => find.descendant(of: find.byType(BottomSheet), matching: f);
  Finder sheetField(String label) => inSheet(find.descendant(
      of: find.byWidgetPredicate((w) => w is AppTextField && w.label == label), matching: find.byType(EditableText)));
  bool fieldHasError(String label) => inSheet(find.descendant(
          of: find.byWidgetPredicate((w) => w is AppTextField && w.label == label), matching: find.text('Required')))
      .evaluate()
      .isNotEmpty;
  Finder buttonWithTooltip(String tooltip, {int at = 0}) =>
      find.byWidgetPredicate((w) => w is IconButton && w.tooltip == tooltip).at(at);
  Finder addAddressRow() => find.text(AppStrings.addAddress);
  Finder saveButton() => inSheet(find.text(AppStrings.saveAddress));

  Future<void> fill(WidgetTester tester, {String? label, String? street, String? city, String? state, String? zip}) async {
    final values = {
      AppStrings.label: label,
      AppStrings.streetAddress: street,
      AppStrings.city: city,
      AppStrings.state: state,
      AppStrings.zipCode: zip,
    };
    for (final e in values.entries) {
      if (e.value == null) continue;
      await tester.enterText(sheetField(e.key), e.value!);
    }
    await tester.pump();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.ensureVisible(saveButton());
    await tester.tap(saveButton());
    await tester.pumpAndSettle();
  }

  String fieldText(WidgetTester tester, String label) =>
      tester.widget<EditableText>(sheetField(label)).controller.text;

  group('the list', () {
    testWidgets('shows each address under its label, with empty parts left out', (tester) async {
      await openProfile(tester);

      expect(find.text(AppStrings.savedAddresses), findsOneWidget);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('12 Rizal St, Manila, NCR, 1000'), findsOneWidget);
      expect(find.text('Office'), findsOneWidget);
      expect(find.text('8 Ayala Ave, Makati, 1226'), findsOneWidget);
    });

    testWidgets('marks only the default address with "Default", and gives it no set-as-default button', (tester) async {
      await openProfile(tester);

      expect(find.text(AppStrings.defaultLabel), findsOneWidget);
      expect(find.descendant(of: row('Home'), matching: find.text(AppStrings.defaultLabel)), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is IconButton && w.tooltip == AppStrings.setAsDefault), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is IconButton && w.tooltip == AppStrings.editAddress), findsNWidgets(2));
      expect(find.byWidgetPredicate((w) => w is IconButton && w.tooltip == AppStrings.deleteAddress), findsNWidgets(2));
    });

    testWidgets('with none saved: "No saved addresses" and the Add Address row', (tester) async {
      await openProfile(tester, addresses: []);

      expect(find.text(AppStrings.noSavedAddresses), findsOneWidget);
      expect(addAddressRow(), findsOneWidget);
      expect(find.text(AppStrings.defaultLabel), findsNothing);
    });

    testWidgets('the set-as-default button makes that address the only default', (tester) async {
      await openProfile(tester);

      await tester.tap(buttonWithTooltip(AppStrings.setAsDefault));
      await tester.pumpAndSettle();

      expect(server.madeDefault, ['a2']);
      expect(find.text(AppStrings.defaultLabel), findsOneWidget);
      expect(find.descendant(of: row('Office'), matching: find.text(AppStrings.defaultLabel)), findsOneWidget);
    });
  });

  group('adding an address (profile side of TC-172)', () {
    testWidgets('opens a sheet titled "Add Address" with the label "Home" and empty fields', (tester) async {
      await openProfile(tester);

      await tester.tap(addAddressRow());
      await tester.pumpAndSettle();

      expect(inSheet(find.text(AppStrings.addAddress)), findsOneWidget);
      expect(fieldText(tester, AppStrings.label), 'Home');
      expect(fieldText(tester, AppStrings.streetAddress), isEmpty);
      expect(fieldText(tester, AppStrings.city), isEmpty);
    });

    testWidgets('saving sends the trimmed fields, closes the sheet, and lists the address once', (tester) async {
      await openProfile(tester);
      await tester.tap(addAddressRow());
      await tester.pumpAndSettle();

      await fill(tester, label: ' Parents ', street: '  5 Mabini St ', city: ' Cebu ', state: 'Cebu', zip: '6000');
      await save(tester);

      expect(server.added, [
        {'label': 'Parents', 'street': '5 Mabini St', 'city': 'Cebu', 'state': 'Cebu', 'zipCode': '6000', 'country': ''},
      ]);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('5 Mabini St, Cebu, Cebu, 6000'), findsOneWidget);
      expect(find.text('Parents'), findsOneWidget);
    });

    testWidgets('state and ZIP are optional', (tester) async {
      await openProfile(tester, addresses: []);
      await tester.tap(addAddressRow());
      await tester.pumpAndSettle();

      await fill(tester, street: '5 Mabini St', city: 'Cebu');
      await save(tester);

      expect(server.added.single['state'], '');
      expect(server.added.single['zipCode'], '');
      expect(find.text('5 Mabini St, Cebu'), findsOneWidget);
    });

    testWidgets('the first address saved becomes the default', (tester) async {
      await openProfile(tester, addresses: []);
      await tester.tap(addAddressRow());
      await tester.pumpAndSettle();

      await fill(tester, street: '5 Mabini St', city: 'Cebu');
      await save(tester);

      expect(find.text(AppStrings.defaultLabel), findsOneWidget);
    });

    testWidgets('a blank label is saved as "Home"', (tester) async {
      await openProfile(tester);
      await tester.tap(addAddressRow());
      await tester.pumpAndSettle();

      await fill(tester, label: '   ', street: '5 Mabini St', city: 'Cebu');
      await save(tester);

      expect(server.added.single['label'], 'Home');
    });

    for (final c in [
      (name: 'street', street: '', city: 'Cebu'),
      (name: 'street of only spaces', street: '   ', city: 'Cebu'),
      (name: 'city', street: '5 Mabini St', city: ''),
    ]) {
      testWidgets('an empty ${c.name} sends nothing, says "Required" and the sheet stays open', (tester) async {
        await openProfile(tester);
        await tester.tap(addAddressRow());
        await tester.pumpAndSettle();

        await fill(tester, street: c.street, city: c.city);
        await save(tester);

        expect(inSheet(find.text('Required')), findsOneWidget);
        expect(server.added, isEmpty);
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(server.addresses, hasLength(2));
      });
    }
  });

  group('editing an address (TC-173)', () {
    Future<void> openEdit(WidgetTester tester, {int at = 0}) async {
      await tester.tap(buttonWithTooltip(AppStrings.editAddress, at: at));
      await tester.pumpAndSettle();
    }

    testWidgets('opens a sheet titled "Edit Address" with that address filled in', (tester) async {
      await openProfile(tester);

      await openEdit(tester, at: 1);

      expect(inSheet(find.text(AppStrings.editAddress)), findsOneWidget);
      expect(fieldText(tester, AppStrings.label), 'Office');
      expect(fieldText(tester, AppStrings.streetAddress), '8 Ayala Ave');
      expect(fieldText(tester, AppStrings.city), 'Makati');
      expect(fieldText(tester, AppStrings.state), '');
      expect(fieldText(tester, AppStrings.zipCode), '1226');
    });

    testWidgets('saving a new street and city changes that address only, and the list shows the new values',
        (tester) async {
      await openProfile(tester);
      await openEdit(tester);

      await fill(tester, street: '99 Bonifacio St', city: 'Pasig');
      await save(tester);

      expect(server.edited, hasLength(1));
      expect(server.edited.single.id, 'a1');
      expect(server.edited.single.data['street'], '99 Bonifacio St');
      expect(server.edited.single.data['city'], 'Pasig');
      expect(server.edited.single.data['state'], 'NCR');
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('99 Bonifacio St, Pasig, NCR, 1000'), findsOneWidget);
      expect(find.text('12 Rizal St, Manila, NCR, 1000'), findsNothing);
      expect(find.text('8 Ayala Ave, Makati, 1226'), findsOneWidget);
    });

    testWidgets('an edit keeps the Default label where it was', (tester) async {
      await openProfile(tester);
      await openEdit(tester);

      await fill(tester, street: '99 Bonifacio St');
      await save(tester);

      expect(find.descendant(of: row('Home'), matching: find.text(AppStrings.defaultLabel)), findsOneWidget);
    });

    for (final c in [
      (name: 'street', street: '', city: 'Pasig'),
      (name: 'city', street: '99 Bonifacio St', city: ''),
    ]) {
      testWidgets('with the ${c.name} emptied, nothing is sent, the sheet stays open and the list is unchanged',
          (tester) async {
        await openProfile(tester);
        await openEdit(tester);

        await fill(tester, street: c.street, city: c.city);
        await save(tester);

        expect(inSheet(find.text('Required')), findsOneWidget);
        expect(server.edited, isEmpty);
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(server.addresses.first.street, '12 Rizal St');
      });
    }

    testWidgets('an emptied street or city says "Required" under that field only', (tester) async {
      await openProfile(tester);
      await openEdit(tester);

      await fill(tester, street: '', city: 'Pasig');
      await save(tester);
      expect(inSheet(find.text('Required')), findsOneWidget);
      expect(fieldHasError(AppStrings.streetAddress), isTrue);
      expect(fieldHasError(AppStrings.city), isFalse);

      await fill(tester, street: '99 Bonifacio St', city: '   ');
      await save(tester);
      expect(inSheet(find.text('Required')), findsOneWidget);
      expect(fieldHasError(AppStrings.streetAddress), isFalse);
      expect(fieldHasError(AppStrings.city), isTrue);
      expect(server.edited, isEmpty);
    });

    testWidgets('after fixing the empty field, the same sheet saves the edit', (tester) async {
      await openProfile(tester);
      await openEdit(tester);

      await fill(tester, street: '', city: 'Pasig');
      await save(tester);
      expect(server.edited, isEmpty);

      await fill(tester, street: '99 Bonifacio St');
      await save(tester);

      expect(server.edited.single.data['street'], '99 Bonifacio St');
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('Add Address after an edit opens with empty fields, not the edited address', (tester) async {
      await openProfile(tester);
      await openEdit(tester);
      await tester.tapAt(const Offset(10, 10)); // the dark area above the sheet closes it
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);

      await tester.tap(addAddressRow());
      await tester.pumpAndSettle();

      expect(inSheet(find.text(AppStrings.addAddress)), findsOneWidget);
      expect(fieldText(tester, AppStrings.label), 'Home');
      expect(fieldText(tester, AppStrings.streetAddress), isEmpty);
      expect(fieldText(tester, AppStrings.city), isEmpty);
    });
  });

  group('deleting an address (TC-174)', () {
    Future<void> tapDelete(WidgetTester tester, {int at = 0}) async {
      await tester.tap(buttonWithTooltip(AppStrings.deleteAddress, at: at));
      await tester.pumpAndSettle();
    }

    testWidgets('asks first: the title "Delete address", the question and the address text', (tester) async {
      await openProfile(tester);

      await tapDelete(tester, at: 1);

      expect(find.text(AppStrings.deleteAddress), findsOneWidget);
      expect(find.textContaining(AppStrings.deleteAddressConfirmation), findsOneWidget);
      expect(find.textContaining('8 Ayala Ave, Makati, 1226'), findsWidgets);
      expect(find.byKey(keys.widgets.dialogConfirmButton), findsOneWidget);
      expect(find.byKey(keys.widgets.dialogCancelButton), findsOneWidget);
      expect(server.deleted, isEmpty);
    });

    testWidgets('Cancel keeps the address and sends nothing', (tester) async {
      await openProfile(tester);
      await tapDelete(tester, at: 1);

      await tester.tap(find.byKey(keys.widgets.dialogCancelButton));
      await tester.pumpAndSettle();

      expect(find.textContaining(AppStrings.deleteAddressConfirmation), findsNothing);
      expect(find.text('Office'), findsOneWidget);
      expect(server.deleted, isEmpty);
    });

    testWidgets('confirming removes that address only', (tester) async {
      await openProfile(tester);
      await tapDelete(tester, at: 1);

      await tester.tap(find.byKey(keys.widgets.dialogConfirmButton));
      await tester.pumpAndSettle();

      expect(server.deleted, ['a2']);
      expect(find.text('Office'), findsNothing);
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('deleting the only address shows "No saved addresses"', (tester) async {
      await openProfile(tester, addresses: [addr('a1', isDefault: true)]);
      await tapDelete(tester);

      await tester.tap(find.byKey(keys.widgets.dialogConfirmButton));
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.noSavedAddresses), findsOneWidget);
    });
  });
}
