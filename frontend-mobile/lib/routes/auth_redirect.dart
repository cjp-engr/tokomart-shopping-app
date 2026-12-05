import '../features/auth/presentation/bloc/auth_state.dart';

/// Where the router must send the user, given the sign-in status and the page they asked for.
/// Returns null to stay where they are.
///
/// The mobile app has no guest browsing: a signed-out user can only see /login and /signup,
/// and a signed-in user is moved off them. The role (buyer or seller) is not checked here.
String? authRedirect(AuthStatus status, String location) {
  final isAuthRoute = location.startsWith('/login') || location.startsWith('/signup');

  if (status == AuthStatus.initial) return null;

  if (status == AuthStatus.unauthenticated && !isAuthRoute) {
    return '/login';
  }
  if (status == AuthStatus.authenticated && isAuthRoute) {
    return '/';
  }
  return null;
}
