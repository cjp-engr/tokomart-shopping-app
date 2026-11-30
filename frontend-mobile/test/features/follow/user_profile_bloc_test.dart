import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:toko_mart/features/follow/data/datasources/follow_remote_datasource.dart';
import 'package:toko_mart/features/follow/presentation/bloc/user_profile_bloc.dart';
import 'package:toko_mart/features/follow/presentation/bloc/user_profile_event.dart';
import 'package:toko_mart/features/follow/presentation/bloc/user_profile_state.dart';

import '../../support/shop_fixtures.dart';

class MockFollowRemote extends Mock implements FollowRemoteDataSource {}

// Following and unfollowing a seller from a profile (REQ-PRO-03; TC-088). The count shown is
// the count the server returns, never a local +1 or -1.
void main() {
  late MockFollowRemote ds;

  setUp(() => ds = MockFollowRemote());

  UserProfileBloc build() => UserProfileBloc(ds);

  UserProfileState loaded({bool isFollowing = false, int followers = 3}) => UserProfileState(
        status: UserProfileStatus.loaded,
        user: publicUser(isFollowing: isFollowing, followers: followers),
      );

  group('following from the profile (TC-088)', () {
    blocTest<UserProfileBloc, UserProfileState>(
      'follow: the button turns to "following" and the count is the one the server returned',
      setUp: () => when(() => ds.followUser('seller-1')).thenAnswer((_) async => (isFollowing: true, followersCount: 4)),
      build: build,
      seed: () => loaded(),
      act: (bloc) => bloc.add(UserProfileFollowToggled(targetUserId: 'seller-1', currentlyFollowing: false)),
      expect: () => [loaded(isFollowing: true, followers: 4)],
      verify: (_) {
        verify(() => ds.followUser('seller-1')).called(1);
        verifyNever(() => ds.unfollowUser(any()));
      },
    );

    blocTest<UserProfileBloc, UserProfileState>(
      'unfollow: calls unfollow, not follow, and shows the server count',
      setUp: () => when(() => ds.unfollowUser('seller-1')).thenAnswer((_) async => (isFollowing: false, followersCount: 2)),
      build: build,
      seed: () => loaded(isFollowing: true, followers: 3),
      act: (bloc) => bloc.add(UserProfileFollowToggled(targetUserId: 'seller-1', currentlyFollowing: true)),
      expect: () => [loaded(isFollowing: false, followers: 2)],
      verify: (_) {
        verify(() => ds.unfollowUser('seller-1')).called(1);
        verifyNever(() => ds.followUser(any()));
      },
    );

    blocTest<UserProfileBloc, UserProfileState>(
      'shows the server count even when other people followed in the meantime',
      setUp: () => when(() => ds.followUser('seller-1')).thenAnswer((_) async => (isFollowing: true, followersCount: 10)),
      build: build,
      seed: () => loaded(followers: 3),
      act: (bloc) => bloc.add(UserProfileFollowToggled(targetUserId: 'seller-1', currentlyFollowing: false)),
      verify: (bloc) => expect(bloc.state.user!.followersCount, 10),
    );

    blocTest<UserProfileBloc, UserProfileState>(
      'a failed request changes nothing: the button and the count stay as they were',
      setUp: () => when(() => ds.followUser(any())).thenAnswer((_) async => throw 'No internet connection.'),
      build: build,
      seed: () => loaded(),
      act: (bloc) => bloc.add(UserProfileFollowToggled(targetUserId: 'seller-1', currentlyFollowing: false)),
      expect: () => <UserProfileState>[],
      verify: (bloc) {
        expect(bloc.state.user!.isFollowing, isFalse);
        expect(bloc.state.user!.followersCount, 3);
      },
    );

    blocTest<UserProfileBloc, UserProfileState>(
      'before a profile has loaded there is nothing to toggle, so no request is sent',
      build: build,
      act: (bloc) => bloc.add(UserProfileFollowToggled(targetUserId: 'seller-1', currentlyFollowing: false)),
      expect: () => <UserProfileState>[],
      verify: (_) {
        verifyNever(() => ds.followUser(any()));
        verifyNever(() => ds.unfollowUser(any()));
      },
    );
  });

  group('following from the followers or following list', () {
    final ana = publicUser(id: 'seller-1', isFollowing: false, followers: 1);
    final ben = publicUser(id: 'someone-else', isFollowing: false, followers: 7);

    blocTest<UserProfileBloc, UserProfileState>(
      'updates only the person who was toggled',
      setUp: () => when(() => ds.followUser('seller-1')).thenAnswer((_) async => (isFollowing: true, followersCount: 2)),
      build: build,
      seed: () => UserProfileState(status: UserProfileStatus.loaded, tabUsers: [ana, ben]),
      act: (bloc) => bloc.add(UserProfileTabUserFollowToggled(targetUserId: 'seller-1', currentlyFollowing: false)),
      expect: () => [
        UserProfileState(
          status: UserProfileStatus.loaded,
          tabUsers: [publicUser(id: 'seller-1', isFollowing: true, followers: 2), ben],
        ),
      ],
    );

    blocTest<UserProfileBloc, UserProfileState>(
      'a failed request leaves the list as it was',
      setUp: () => when(() => ds.followUser(any())).thenAnswer((_) async => throw 'Server error'),
      build: build,
      seed: () => UserProfileState(status: UserProfileStatus.loaded, tabUsers: [ana]),
      act: (bloc) => bloc.add(UserProfileTabUserFollowToggled(targetUserId: 'seller-1', currentlyFollowing: false)),
      expect: () => <UserProfileState>[],
    );
  });
}
