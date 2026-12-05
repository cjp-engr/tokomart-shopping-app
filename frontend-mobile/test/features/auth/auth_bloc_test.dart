import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:toko_mart/features/auth/domain/repositories/auth_repository.dart';
import 'package:toko_mart/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:toko_mart/features/auth/presentation/bloc/auth_event.dart';
import 'package:toko_mart/features/auth/presentation/bloc/auth_state.dart';
import 'package:toko_mart/shared/services/storage_service.dart';

import '../../support/shop_fixtures.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

class MockStorage extends Mock implements StorageService {}

// Signing in, failing to sign in, signing out and restoring a session on the mobile app
// (REQ-AUTH-04, REQ-AUTH-11, REQ-AUTH-13; TC-071, TC-612). The repository clears the stored
// token on logout (REQ-AUTH-13); here it is a mock, so these tests prove the bloc asks for it.
void main() {
  late MockAuthRepository repo;
  late MockStorage storage;

  setUp(() {
    repo = MockAuthRepository();
    storage = MockStorage();
    when(() => storage.clear()).thenAnswer((_) async {});
  });

  AuthBloc build() => AuthBloc(repo, storage);

  group('signing in', () {
    blocTest<AuthBloc, AuthState>(
      'a correct login shows the loading state, then the signed-in buyer',
      setUp: () => when(() => repo.login('ana@example.com', 'Secret123'))
          .thenAnswer((_) async => (user: user(), token: 'jwt')),
      build: build,
      act: (bloc) => bloc.add(AuthLoginRequested(email: 'ana@example.com', password: 'Secret123')),
      expect: () => [
        const AuthState(status: AuthStatus.loading),
        AuthState(status: AuthStatus.authenticated, user: user()),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      'a wrong password shows the server message and leaves nobody signed in (TC-612)',
      setUp: () => when(() => repo.login(any(), any())).thenAnswer((_) async => throw 'Invalid email or password'),
      build: build,
      act: (bloc) => bloc.add(AuthLoginRequested(email: 'ana@example.com', password: 'wrong')),
      expect: () => [
        const AuthState(status: AuthStatus.loading),
        const AuthState(status: AuthStatus.failure, errorMessage: 'Invalid email or password'),
      ],
      verify: (bloc) {
        expect(bloc.state.isAuthenticated, isFalse);
        expect(bloc.state.user, isNull);
      },
    );

    blocTest<AuthBloc, AuthState>(
      'an unreachable server is reported with its own message',
      setUp: () => when(() => repo.login(any(), any())).thenAnswer((_) async => throw 'No internet connection.'),
      build: build,
      act: (bloc) => bloc.add(AuthLoginRequested(email: 'ana@example.com', password: 'Secret123')),
      verify: (bloc) {
        expect(bloc.state.status, AuthStatus.failure);
        expect(bloc.state.errorMessage, 'No internet connection.');
      },
    );

    blocTest<AuthBloc, AuthState>(
      'a retry after a failure clears the old message',
      setUp: () => when(() => repo.login(any(), any())).thenAnswer((_) async => (user: user(), token: 'jwt')),
      build: build,
      seed: () => const AuthState(status: AuthStatus.failure, errorMessage: 'Invalid email or password'),
      act: (bloc) => bloc.add(AuthLoginRequested(email: 'ana@example.com', password: 'Secret123')),
      expect: () => [
        const AuthState(status: AuthStatus.loading),
        AuthState(status: AuthStatus.authenticated, user: user()),
      ],
    );
  });

  group('signing out (TC-071)', () {
    blocTest<AuthBloc, AuthState>(
      'ends the session: the repository clears the stored token and the app is signed out',
      setUp: () => when(() => repo.logout()).thenAnswer((_) async {}),
      build: build,
      seed: () => AuthState(status: AuthStatus.authenticated, user: user()),
      act: (bloc) => bloc.add(AuthLogoutRequested()),
      verify: (bloc) {
        verify(() => repo.logout()).called(1);
        expect(bloc.state.status, AuthStatus.unauthenticated);
        expect(bloc.state.isAuthenticated, isFalse);
      },
    );

    // Fixed 2026-11-30: AuthState.copyWith(user: null) used to keep the old user (`user ?? this.user`),
    // so logout left the previous user's profile in memory. It now takes `clearUser: true`.
    test(
      'forgets the signed-in user in memory',
      () async {
        when(() => repo.login(any(), any())).thenAnswer((_) async => (user: user(), token: 'jwt'));
        when(() => repo.logout()).thenAnswer((_) async {});
        final bloc = build();
        addTearDown(bloc.close);

        bloc.add(AuthLoginRequested(email: 'ana@example.com', password: 'Secret123'));
        await bloc.stream.firstWhere((s) => s.status == AuthStatus.authenticated);
        bloc.add(AuthLogoutRequested());
        await bloc.stream.firstWhere((s) => s.status == AuthStatus.unauthenticated);

        expect(bloc.state.user, isNull);
      },
    );
  });

  group('restoring a session when the app opens', () {
    blocTest<AuthBloc, AuthState>(
      'with no saved token: signed out, and the server is not asked',
      setUp: () => when(() => storage.getToken()).thenAnswer((_) async => null),
      build: build,
      act: (bloc) => bloc.add(AuthCheckRequested()),
      expect: () => [const AuthState(status: AuthStatus.unauthenticated)],
      verify: (_) => verifyNever(() => repo.getMe()),
    );

    blocTest<AuthBloc, AuthState>(
      'with a valid token: signed in as the user the server returns',
      setUp: () {
        when(() => storage.getToken()).thenAnswer((_) async => 'jwt');
        when(() => repo.getMe()).thenAnswer((_) async => user());
      },
      build: build,
      act: (bloc) => bloc.add(AuthCheckRequested()),
      expect: () => [AuthState(status: AuthStatus.authenticated, user: user())],
    );

    blocTest<AuthBloc, AuthState>(
      'with an expired token: the stored session is wiped and the app is signed out',
      setUp: () {
        when(() => storage.getToken()).thenAnswer((_) async => 'expired');
        when(() => repo.getMe()).thenAnswer((_) async => throw 'Session expired. Please sign in again.');
      },
      build: build,
      act: (bloc) => bloc.add(AuthCheckRequested()),
      expect: () => [const AuthState(status: AuthStatus.unauthenticated)],
      verify: (_) => verify(() => storage.clear()).called(1),
    );
  });
}
