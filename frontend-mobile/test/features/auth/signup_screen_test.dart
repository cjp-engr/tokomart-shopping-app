import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:toko_mart/core/theme/app_theme.dart';
import 'package:toko_mart/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:toko_mart/features/auth/presentation/bloc/auth_event.dart';
import 'package:toko_mart/features/auth/presentation/bloc/auth_state.dart';
import 'package:toko_mart/features/auth/presentation/screens/signup_screen.dart';
import 'package:toko_mart/keys.dart';

class MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

// The mobile signup form (REQ-PAR-03; TC-070, TC-606). The mobile rule is a minimum of 6 characters,
// the same as the API. The web form is stricter (8 with upper case, lower case and a digit, TC-004).
// The bloc is a mock here, so these tests prove what the form accepts and sends, not the server.
void main() {
  late MockAuthBloc bloc;
  late List<AuthEvent> events;

  setUpAll(() => registerFallbackValue(AuthCheckRequested()));

  setUp(() {
    bloc = MockAuthBloc();
    events = [];
    whenListen(bloc, const Stream<AuthState>.empty(), initialState: const AuthState());
    // Record what the screen sends, so a test can also say "nothing was sent".
    when(() => bloc.add(any())).thenAnswer((i) {
      events.add(i.positionalArguments.first as AuthEvent);
    });
  });

  Future<void> pumpSignup(WidgetTester tester) async {
    // A tall screen, so the whole form and its button are on screen without scrolling.
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: BlocProvider<AuthBloc>.value(value: bloc, child: const SignupScreen()),
    ));
  }

  Finder field(Key key) => find.descendant(of: find.byKey(key), matching: find.byType(TextFormField));

  Future<void> fill(
    WidgetTester tester, {
    String first = 'Ana',
    String last = 'Cruz',
    String email = 'ana@example.com',
    String password = 'abc123',
    String? confirm,
  }) async {
    await tester.enterText(field(keys.auth.signupFirstNameField), first);
    await tester.enterText(field(keys.auth.signupLastNameField), last);
    await tester.enterText(field(keys.auth.signupEmailField), email);
    await tester.enterText(field(keys.auth.signupPasswordField), password);
    await tester.enterText(field(keys.auth.signupConfirmPasswordField), confirm ?? password);
  }

  Future<void> submit(WidgetTester tester) async {
    await tester.tap(find.byKey(keys.auth.signupButton));
    await tester.pump();
  }

  List<AuthSignupRequested> sent() => events.whereType<AuthSignupRequested>().toList();

  group('the password rule (TC-070, TC-606)', () {
    for (final c in [(5, false), (6, true), (7, true)]) {
      testWidgets('${c.$1} characters is ${c.$2 ? 'accepted' : 'rejected'}', (tester) async {
        await pumpSignup(tester);
        await fill(tester, password: 'a' * c.$1);
        await submit(tester);

        expect(find.text('Min 6 characters'), c.$2 ? findsNothing : findsOneWidget);
        expect(sent(), hasLength(c.$2 ? 1 : 0));
      });
    }

    testWidgets('a 6-character password with no capital letter or digit is accepted, unlike on the web (TC-606)',
        (tester) async {
      await pumpSignup(tester);
      await fill(tester, password: 'abcdef');
      await submit(tester);

      expect(find.text('Min 6 characters'), findsNothing);
      expect(sent().single.password, 'abcdef');
    });

    testWidgets('an empty password asks for one', (tester) async {
      await pumpSignup(tester);
      await fill(tester, password: '', confirm: '');
      await submit(tester);

      expect(find.text('Password is required'), findsOneWidget);
      expect(sent(), isEmpty);
    });

    testWidgets('the confirmation must match', (tester) async {
      await pumpSignup(tester);
      await fill(tester, password: 'abc123', confirm: 'abc124');
      await submit(tester);

      expect(find.text('Passwords do not match'), findsOneWidget);
      expect(sent(), isEmpty);
    });
  });

  group('the other fields', () {
    testWidgets('an email without @ is rejected', (tester) async {
      await pumpSignup(tester);
      await fill(tester, email: 'ana.example.com');
      await submit(tester);

      expect(find.text('Enter a valid email'), findsOneWidget);
      expect(sent(), isEmpty);
    });

    testWidgets('an empty email asks for one', (tester) async {
      await pumpSignup(tester);
      await fill(tester, email: '  ');
      await submit(tester);

      expect(find.text('Email is required'), findsOneWidget);
      expect(sent(), isEmpty);
    });

    testWidgets('first and last names are required, spaces only do not count', (tester) async {
      await pumpSignup(tester);
      await fill(tester, first: '   ', last: '');
      await submit(tester);

      expect(find.text('Required'), findsNWidgets(2));
      expect(sent(), isEmpty);
    });

    testWidgets('an empty form shows every message at once and sends nothing', (tester) async {
      await pumpSignup(tester);
      await submit(tester);

      expect(find.text('Required'), findsNWidgets(2));
      expect(find.text('Email is required'), findsOneWidget);
      expect(find.text('Password is required'), findsOneWidget);
      expect(sent(), isEmpty);
    });
  });

  group('submitting', () {
    testWidgets('a valid form sends the details once, with the names and email trimmed (TC-070)', (tester) async {
      await pumpSignup(tester);
      await fill(tester, first: ' Ana ', last: ' Cruz ', email: ' ana@example.com ', password: 'abc123');
      await submit(tester);

      final event = sent().single;
      expect(event.firstName, 'Ana');
      expect(event.lastName, 'Cruz');
      expect(event.email, 'ana@example.com');
      expect(event.password, 'abc123');
    });

    testWidgets('while the account is being created the button cannot be pressed again', (tester) async {
      whenListen(bloc, const Stream<AuthState>.empty(), initialState: const AuthState(status: AuthStatus.loading));
      await pumpSignup(tester);

      final button = tester.widget<ElevatedButton>(
          find.descendant(of: find.byKey(keys.auth.signupButton), matching: find.byType(ElevatedButton)));
      expect(button.onPressed, isNull);
    });

    testWidgets('a failure shows the server message in a snack bar', (tester) async {
      whenListen(
        bloc,
        Stream.fromIterable(
            [const AuthState(status: AuthStatus.failure, errorMessage: 'An account with this email already exists')]),
        initialState: const AuthState(),
      );
      await pumpSignup(tester);
      await tester.pump();
      await tester.pump();

      expect(find.text('An account with this email already exists'), findsOneWidget);
    });
  });
}
