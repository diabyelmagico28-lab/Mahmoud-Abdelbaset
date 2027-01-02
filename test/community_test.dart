import 'package:deutschmeister/screens/community_screen.dart';
import 'package:deutschmeister/services/community_service.dart';
import 'package:deutschmeister/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Profile persistence, post creation, filtering, likes and comments',
      () async {
    final service = CommunityService();
    expect(service.isFirebaseConfigured, isFalse);

    final profile = await service.getOrCreateProfile(defaultLevel: 'B1');
    final saved = await service.saveProfile(
      profile.copyWith(nickname: 'Mahmoud', level: 'B2', bio: 'Übe täglich'),
    );
    expect(saved.nickname, 'Mahmoud');
    expect(saved.level, 'B2');

    final reloaded = await service.getOrCreateProfile();
    expect(reloaded.uid, saved.uid);
    expect(reloaded.nickname, 'Mahmoud');

    final created = await service.createPost(
      author: saved,
      content: 'Obwohl es regnet, gehe ich spazieren.',
      needsCorrection: true,
    );
    expect(created.level, 'B2');
    expect(created.needsCorrection, isTrue);

    final b2Posts = await service.fetchPosts(levelFilter: 'B2');
    expect(b2Posts.any((p) => p.id == created.id), isTrue);
    final a1Posts = await service.fetchPosts(levelFilter: 'A1');
    expect(a1Posts.any((p) => p.id == created.id), isFalse);

    final liked = await service.toggleLike(postId: created.id, uid: saved.uid);
    expect(liked?.likedBy, contains(saved.uid));
    final unliked =
        await service.toggleLike(postId: created.id, uid: saved.uid);
    expect(unliked?.likedBy, isNot(contains(saved.uid)));

    await service.addComment(
      postId: created.id,
      author: saved,
      content: 'Sehr guter Satz!',
    );
    final comments = await service.fetchComments(created.id);
    expect(comments.length, 1);
    expect(comments.single.content, 'Sehr guter Satz!');
  });

  test('1-to-1 chat room ID, messaging, blocking and reporting', () async {
    final service = CommunityService();
    final me = await service.getOrCreateProfile(defaultLevel: 'A2');
    final partners = await service.fetchPartners(excludeUid: me.uid);
    expect(partners.isNotEmpty, isTrue);
    final partner = partners.first;

    final room1 = CommunityService.chatRoomId(me.uid, partner.uid);
    final room2 = CommunityService.chatRoomId(partner.uid, me.uid);
    expect(room1, room2);

    await service.sendMessage(
      roomId: room1,
      sender: me,
      content: 'Hallo, wie geht es dir?',
    );
    final msgs = await service.fetchMessages(room1);
    expect(msgs.length, 1);
    expect(msgs.single.content, 'Hallo, wie geht es dir?');

    await service.reportContent(
      targetType: 'user',
      targetId: partner.uid,
      reason: 'Spam',
    );
    final reports = await service.getLocalReports();
    expect(reports.length, 1);
    expect(reports.single['targetId'], partner.uid);

    await service.blockUser(partner.uid);
    final postsAfterBlock = await service.fetchPosts();
    expect(postsAfterBlock.any((p) => p.authorUid == partner.uid), isFalse);
    final partnersAfterBlock = await service.fetchPartners(excludeUid: me.uid);
    expect(partnersAfterBlock.any((p) => p.uid == partner.uid), isFalse);
  });

  testWidgets('CommunityScreen renders cleanly in 320px RTL viewport',
      (t) async {
    await t.binding.setSurfaceSize(const Size(320, 780));
    addTearDown(() => t.binding.setSurfaceSize(null));

    final appState = AppState()..activeLevel = 'B1';
    final service = CommunityService();
    await t.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: CommunityScreen(appState: appState, service: service),
        ),
      ),
    );
    await t.pumpAndSettle();

    expect(find.text('مجتمع المتعلمين'), findsOneWidget);
    expect(find.text('الخلاصة'), findsOneWidget);
    expect(find.text('شركاء الممارسة'), findsOneWidget);
    expect(find.text('Mona'), findsOneWidget);

    await t.tap(find.text('شركاء الممارسة'));
    await t.pumpAndSettle();
    expect(find.text('Tarek'), findsOneWidget);
  });
}
