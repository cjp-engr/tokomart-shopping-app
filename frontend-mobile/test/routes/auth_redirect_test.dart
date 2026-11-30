import 'package:flutter_test/flutter_test.dart';
import 'package:toko_mart/features/auth/presentation/bloc/auth_state.dart';
import 'package:toko_mart/routes/auth_redirect.dart';

// The mobile auth gate (REQ-PAR-01; TC-069, and the UI leg of TC-611). The mobile app has no guest
// browsing: signed out means /login or /signup only; signed in means off those two pages.
void main() {
  // One page of each kind the app has: the tabs, a detail page, checkout, and the seller pages.
  const appPages = [
    '/',
    '/orders',
    '/wishlist',
    '/profile',
    '/payment-methods',
    '/cart',
    '/checkout',
    '/products/abc123',
    '/orders/o1',
    '/users/u2',
    '/seller-profile/s1',
    '/seller',
    '/seller/add',
    '/seller/edit/p1',
  ];

  group('signed out', () {
    for (final page in appPages) {
      test('$page goes to /login', () {
        expect(authRedirect(AuthStatus.unauthenticated, page), '/login');
      });
    }

    test('/login and /signup stay where they are', () {
      expect(authRedirect(AuthStatus.unauthenticated, '/login'), isNull);
      expect(authRedirect(AuthStatus.unauthenticated, '/signup'), isNull);
    });
  });

  group('signed in (TC-069)', () {
    test('/login goes to the products home', () {
      expect(authRedirect(AuthStatus.authenticated, '/login'), '/');
    });

    test('/signup goes to the products home', () {
      expect(authRedirect(AuthStatus.authenticated, '/signup'), '/');
    });

    for (final page in appPages) {
      test('$page stays where it is', () {
        expect(authRedirect(AuthStatus.authenticated, page), isNull);
      });
    }
  });

  group('while the session is still being checked or a login is in flight', () {
    test('at start-up (initial) nothing moves, so the app does not flash /login before the saved token is read', () {
      for (final page in [...appPages, '/login', '/signup']) {
        expect(authRedirect(AuthStatus.initial, page), isNull, reason: page);
      }
    });

    test('while signing in (loading) nothing moves', () {
      for (final page in ['/login', '/signup', '/cart']) {
        expect(authRedirect(AuthStatus.loading, page), isNull, reason: page);
      }
    });

    test('a failed login stays on /login to show the error (TC-612)', () {
      expect(authRedirect(AuthStatus.failure, '/login'), isNull);
      expect(authRedirect(AuthStatus.failure, '/signup'), isNull);
    });
  });

  group('the role is not checked here (TC-611, UI leg)', () {
    // A signed-in user of any role reaches the seller pages. The seller-only rule is enforced by
    // the API (403, TC-053) and by what the seller screens show, not by this redirect.
    test('a signed-in user is not redirected from the seller pages', () {
      for (final page in ['/seller', '/seller/add', '/seller/edit/p1']) {
        expect(authRedirect(AuthStatus.authenticated, page), isNull, reason: page);
      }
    });
  });
}
