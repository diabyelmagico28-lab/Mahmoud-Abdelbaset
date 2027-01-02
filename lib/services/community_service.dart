import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/community_models.dart';

/// Community backend supporting Firebase Spark (REST Auth + Firestore) when
/// configured via `--dart-define`, with a full local preview fallback stored
/// in `SharedPreferences` when unconfigured.
class CommunityService {
  static const String _projectId =
      String.fromEnvironment('DM_FIREBASE_PROJECT_ID');
  static const String _apiKey = String.fromEnvironment('DM_FIREBASE_API_KEY');

  static const String _kProfile = 'dm_community_profile_v1';
  static const String _kPosts = 'dm_community_posts_v1';
  static const String _kComments = 'dm_community_comments_v1';
  static const String _kPartners = 'dm_community_partners_v1';
  static const String _kMessages = 'dm_community_messages_v1';
  static const String _kBlocked = 'dm_community_blocked_v1';
  static const String _kReports = 'dm_community_reports_v1';
  static const String _kSeeded = 'dm_community_seeded_v1';

  final http.Client _client;
  final String projectId;
  final String apiKey;

  String? _idToken;
  String? _remoteUid;

  CommunityService({
    http.Client? client,
    String? projectId,
    String? apiKey,
  })  : _client = client ?? http.Client(),
        projectId = projectId ?? _projectId,
        apiKey = apiKey ?? _apiKey;

  bool get isFirebaseConfigured =>
      projectId.trim().isNotEmpty && apiKey.trim().isNotEmpty;

  static String chatRoomId(String a, String b) {
    final pair = [a.trim(), b.trim()]..sort();
    return '${pair[0]}__${pair[1]}';
  }

  static String sanitizeText(String input, {int maxLength = 500}) {
    final cleaned = input.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.length <= maxLength) return cleaned;
    return cleaned.substring(0, maxLength);
  }

  static String _newId(String prefix) {
    final ms = DateTime.now().millisecondsSinceEpoch;
    final r = Random.secure().nextInt(0xFFFFFF).toRadixString(16);
    return '${prefix}_${ms}_$r';
  }

  Future<String?> _ensureRemoteAuth() async {
    if (!isFirebaseConfigured) return null;
    if (_idToken != null && _remoteUid != null) return _idToken;
    final uri = Uri.parse(
      'https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=$apiKey',
    );
    final res = await _client
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'returnSecureToken': true}),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) return null;
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    _idToken = body['idToken']?.toString();
    _remoteUid = body['localId']?.toString();
    return _idToken;
  }

  Uri _firestoreDocUri(String path) => Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$projectId/databases/(default)/documents/$path',
      );

  static Map<String, dynamic> _toFirestoreFields(Map<String, dynamic> map) {
    final fields = <String, dynamic>{};
    map.forEach((key, value) {
      if (value is bool) {
        fields[key] = {'booleanValue': value};
      } else if (value is int) {
        fields[key] = {'integerValue': value.toString()};
      } else if (value is List) {
        fields[key] = {
          'arrayValue': {
            'values': value
                .map((e) => <String, dynamic>{'stringValue': e.toString()})
                .toList(),
          },
        };
      } else {
        fields[key] = {'stringValue': (value ?? '').toString()};
      }
    });
    return fields;
  }

  static Map<String, dynamic> _fromFirestoreDoc(Map<String, dynamic> doc) {
    final out = <String, dynamic>{};
    final name = doc['name']?.toString() ?? '';
    if (name.contains('/')) {
      out['id'] = name.split('/').last;
    }
    final fields = (doc['fields'] as Map<String, dynamic>?) ?? const {};
    fields.forEach((k, raw) {
      if (raw is! Map) return;
      if (raw.containsKey('stringValue')) {
        out[k] = raw['stringValue'];
      } else if (raw.containsKey('booleanValue')) {
        out[k] = raw['booleanValue'];
      } else if (raw.containsKey('integerValue')) {
        out[k] = int.tryParse(raw['integerValue'].toString()) ?? 0;
      } else if (raw.containsKey('arrayValue')) {
        final values = (raw['arrayValue']?['values'] as List<dynamic>?) ?? [];
        out[k] = values
            .whereType<Map>()
            .map((e) => (e['stringValue'] ?? '').toString())
            .toList();
      }
    });
    return out;
  }

  Future<void> _seedLocalIfNeeded(SharedPreferences prefs) async {
    if (prefs.getBool(_kSeeded) == true) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final samplePartners = [
      CommunityProfile(
        uid: 'sample_a2_mona',
        nickname: 'Mona',
        level: 'A2',
        bio: 'أبحث عن شريك لتدريب محادثة A2 يوميًا',
        lastActiveMs: now - 5 * 60 * 1000,
      ),
      CommunityProfile(
        uid: 'sample_b1_tarek',
        nickname: 'Tarek',
        level: 'B1',
        bio: 'أستعد لامتحان B1 وأحب تصحيح الجمل',
        lastActiveMs: now - 15 * 60 * 1000,
      ),
      CommunityProfile(
        uid: 'sample_c1_lina',
        nickname: 'Lina',
        level: 'C1',
        bio: 'Diskussionen zu Beruf, Studium und Kultur',
        lastActiveMs: now - 40 * 60 * 1000,
      ),
    ];
    final samplePosts = [
      CommunityPost(
        id: 'seed_post_1',
        authorUid: 'sample_a2_mona',
        authorName: 'Mona',
        level: 'A2',
        content: 'Heute bin ich in die Bibliothek gegangen, um Deutsch zu üben. '
            'Ist dieser Satz richtig?',
        needsCorrection: true,
        createdAtMs: now - 2 * 3600 * 1000,
        likedBy: const ['sample_b1_tarek'],
        commentCount: 1,
      ),
      CommunityPost(
        id: 'seed_post_2',
        authorUid: 'sample_b1_tarek',
        authorName: 'Tarek',
        level: 'B1',
        content: 'Tipp für B1: Schreibt jeden Abend 3 Sätze mit Konnektoren '
            'wie obwohl, deshalb und trotzdem!',
        createdAtMs: now - 5 * 3600 * 1000,
        likedBy: const ['sample_a2_mona', 'sample_c1_lina'],
        commentCount: 0,
      ),
      CommunityPost(
        id: 'seed_post_3',
        authorUid: 'sample_c1_lina',
        authorName: 'Lina',
        level: 'C1',
        content: 'Wie formuliert ihr "aufgrund der Tatsache, dass" natürlicher '
            'in einem Essay?',
        needsCorrection: true,
        createdAtMs: now - 9 * 3600 * 1000,
        likedBy: const ['sample_b1_tarek'],
        commentCount: 0,
      ),
    ];
    final sampleComments = [
      CommunityComment(
        id: 'seed_c_1',
        postId: 'seed_post_1',
        authorUid: 'sample_b1_tarek',
        authorName: 'Tarek',
        authorLevel: 'B1',
        content: 'Ja, perfekt! "um ... zu üben" ist genau richtig.',
        createdAtMs: now - 3600 * 1000,
      ),
    ];
    await prefs.setString(
      _kPartners,
      jsonEncode(samplePartners.map((e) => e.toJson()).toList()),
    );
    await prefs.setString(
      _kPosts,
      jsonEncode(samplePosts.map((e) => e.toJson()).toList()),
    );
    await prefs.setString(
      _kComments,
      jsonEncode(sampleComments.map((e) => e.toJson()).toList()),
    );
    await prefs.setBool(_kSeeded, true);
  }

  Future<CommunityProfile> getOrCreateProfile({
    String defaultLevel = 'A1',
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await _seedLocalIfNeeded(prefs);
    final raw = prefs.getString(_kProfile);
    if (raw != null && raw.isNotEmpty) {
      return CommunityProfile.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    }
    String uid = _newId('u');
    if (isFirebaseConfigured) {
      try {
        await _ensureRemoteAuth();
        if (_remoteUid != null && _remoteUid!.isNotEmpty) {
          uid = _remoteUid!;
        }
      } catch (_) {}
    }
    final safeLevel =
        kCommunityLevels.contains(defaultLevel) ? defaultLevel : 'A1';
    final profile = CommunityProfile(
      uid: uid,
      nickname: 'Learner_${uid.substring(max(0, uid.length - 4))}',
      level: safeLevel,
      lastActiveMs: DateTime.now().millisecondsSinceEpoch,
    );
    await prefs.setString(_kProfile, jsonEncode(profile.toJson()));
    return profile;
  }

  Future<CommunityProfile> saveProfile(CommunityProfile profile) async {
    final prefs = await SharedPreferences.getInstance();
    final updated = profile.copyWith(
      nickname: sanitizeText(profile.nickname, maxLength: 32).isEmpty
          ? 'Learner'
          : sanitizeText(profile.nickname, maxLength: 32),
      level: kCommunityLevels.contains(profile.level) ? profile.level : 'A1',
      bio: sanitizeText(profile.bio, maxLength: 140),
      lastActiveMs: DateTime.now().millisecondsSinceEpoch,
    );
    await prefs.setString(_kProfile, jsonEncode(updated.toJson()));
    if (isFirebaseConfigured) {
      try {
        final token = await _ensureRemoteAuth();
        if (token != null) {
          await _client
              .patch(
                _firestoreDocUri('partners/${updated.uid}'),
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $token',
                },
                body: jsonEncode({
                  'fields': _toFirestoreFields(updated.toJson()),
                }),
              )
              .timeout(const Duration(seconds: 12));
        }
      } catch (_) {}
    }
    return updated;
  }

  Future<Set<String>> getBlockedUids() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_kBlocked) ?? const []).toSet();
  }

  Future<bool> isBlocked(String uid) async =>
      (await getBlockedUids()).contains(uid);

  Future<void> blockUser(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final current = (prefs.getStringList(_kBlocked) ?? const []).toSet();
    current.add(uid);
    await prefs.setStringList(_kBlocked, current.toList());
  }

  Future<void> unblockUser(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final current = (prefs.getStringList(_kBlocked) ?? const []).toSet();
    current.remove(uid);
    await prefs.setStringList(_kBlocked, current.toList());
  }

  Future<void> reportContent({
    required String targetType,
    required String targetId,
    required String reason,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final profile = await getOrCreateProfile();
    final report = {
      'id': _newId('rep'),
      'targetType': sanitizeText(targetType, maxLength: 32),
      'targetId': sanitizeText(targetId, maxLength: 80),
      'reason': sanitizeText(reason, maxLength: 200),
      'reporterUid': profile.uid,
      'createdAtMs': DateTime.now().millisecondsSinceEpoch,
    };
    final list = _decodeList(prefs.getString(_kReports));
    list.add(report);
    await prefs.setString(_kReports, jsonEncode(list));
    if (isFirebaseConfigured) {
      try {
        final token = await _ensureRemoteAuth();
        if (token != null) {
          await _client
              .post(
                _firestoreDocUri('reports'),
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $token',
                },
                body: jsonEncode({'fields': _toFirestoreFields(report)}),
              )
              .timeout(const Duration(seconds: 12));
        }
      } catch (_) {}
    }
  }

  Future<List<Map<String, dynamic>>> getLocalReports() async {
    final prefs = await SharedPreferences.getInstance();
    return _decodeList(prefs.getString(_kReports));
  }

  static List<Map<String, dynamic>> _decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded.whereType<Map<String, dynamic>>().toList();
  }

  Future<List<CommunityPost>> fetchPosts({String? levelFilter}) async {
    final prefs = await SharedPreferences.getInstance();
    await _seedLocalIfNeeded(prefs);
    final blocked = await getBlockedUids();
    List<CommunityPost> posts = [];

    if (isFirebaseConfigured) {
      try {
        final token = await _ensureRemoteAuth();
        if (token != null) {
          final res = await _client.get(
            _firestoreDocUri('posts?pageSize=60'),
            headers: {'Authorization': 'Bearer $token'},
          ).timeout(const Duration(seconds: 12));
          if (res.statusCode >= 200 && res.statusCode < 300) {
            final data = jsonDecode(res.body) as Map<String, dynamic>;
            final docs = (data['documents'] as List<dynamic>?) ?? const [];
            posts = docs
                .whereType<Map<String, dynamic>>()
                .map((d) => CommunityPost.fromJson(_fromFirestoreDoc(d)))
                .toList();
          }
        }
      } catch (_) {}
    }

    if (posts.isEmpty) {
      posts = _decodeList(prefs.getString(_kPosts))
          .map(CommunityPost.fromJson)
          .toList();
    }

    posts = posts.where((p) => !blocked.contains(p.authorUid)).toList();
    if (levelFilter != null &&
        levelFilter.isNotEmpty &&
        levelFilter != 'ALL') {
      posts = posts.where((p) => p.level == levelFilter).toList();
    }
    posts.sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
    return posts;
  }

  Future<CommunityPost> createPost({
    required CommunityProfile author,
    required String content,
    bool needsCorrection = false,
    String? level,
  }) async {
    final cleaned = sanitizeText(content);
    if (cleaned.isEmpty) {
      throw const FormatException('Post content cannot be empty');
    }
    final prefs = await SharedPreferences.getInstance();
    await _seedLocalIfNeeded(prefs);
    final post = CommunityPost(
      id: _newId('post'),
      authorUid: author.uid,
      authorName: author.nickname,
      level: level ?? author.level,
      content: cleaned,
      needsCorrection: needsCorrection,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    final list = _decodeList(prefs.getString(_kPosts));
    list.add(post.toJson());
    await prefs.setString(_kPosts, jsonEncode(list));

    if (isFirebaseConfigured) {
      try {
        final token = await _ensureRemoteAuth();
        if (token != null) {
          await _client
              .patch(
                _firestoreDocUri('posts/${post.id}'),
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $token',
                },
                body: jsonEncode({'fields': _toFirestoreFields(post.toJson())}),
              )
              .timeout(const Duration(seconds: 12));
        }
      } catch (_) {}
    }
    return post;
  }

  Future<CommunityPost?> toggleLike({
    required String postId,
    required String uid,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await _seedLocalIfNeeded(prefs);
    final rawList = _decodeList(prefs.getString(_kPosts));
    CommunityPost? updatedPost;
    for (var i = 0; i < rawList.length; i++) {
      final p = CommunityPost.fromJson(rawList[i]);
      if (p.id == postId) {
        final likes = p.likedBy.toSet();
        if (!likes.remove(uid)) {
          likes.add(uid);
        }
        updatedPost = p.copyWith(likedBy: likes.toList());
        rawList[i] = updatedPost.toJson();
        break;
      }
    }
    await prefs.setString(_kPosts, jsonEncode(rawList));
    if (updatedPost != null && isFirebaseConfigured) {
      try {
        final token = await _ensureRemoteAuth();
        if (token != null) {
          await _client
              .patch(
                _firestoreDocUri(
                    'posts/${updatedPost.id}?updateMask.fieldPaths=likedBy'),
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $token',
                },
                body: jsonEncode({
                  'fields': _toFirestoreFields({'likedBy': updatedPost.likedBy})
                }),
              )
              .timeout(const Duration(seconds: 12));
        }
      } catch (_) {}
    }
    return updatedPost;
  }

  Future<List<CommunityComment>> fetchComments(String postId) async {
    final prefs = await SharedPreferences.getInstance();
    await _seedLocalIfNeeded(prefs);
    final blocked = await getBlockedUids();
    List<CommunityComment> comments = [];
    if (isFirebaseConfigured) {
      try {
        final token = await _ensureRemoteAuth();
        if (token != null) {
          final res = await _client.get(
            _firestoreDocUri('posts/$postId/comments?pageSize=60'),
            headers: {'Authorization': 'Bearer $token'},
          ).timeout(const Duration(seconds: 12));
          if (res.statusCode >= 200 && res.statusCode < 300) {
            final data = jsonDecode(res.body) as Map<String, dynamic>;
            final docs = (data['documents'] as List<dynamic>?) ?? const [];
            comments = docs
                .whereType<Map<String, dynamic>>()
                .map((d) => CommunityComment.fromJson(_fromFirestoreDoc(d)))
                .toList();
          }
        }
      } catch (_) {}
    }
    if (comments.isEmpty) {
      comments = _decodeList(prefs.getString(_kComments))
          .map(CommunityComment.fromJson)
          .where((c) => c.postId == postId)
          .toList();
    }
    comments = comments.where((c) => !blocked.contains(c.authorUid)).toList();
    comments.sort((a, b) => a.createdAtMs.compareTo(b.createdAtMs));
    return comments;
  }

  Future<CommunityComment> addComment({
    required String postId,
    required CommunityProfile author,
    required String content,
  }) async {
    final cleaned = sanitizeText(content, maxLength: 350);
    if (cleaned.isEmpty) {
      throw const FormatException('Comment cannot be empty');
    }
    final prefs = await SharedPreferences.getInstance();
    await _seedLocalIfNeeded(prefs);
    final comment = CommunityComment(
      id: _newId('c'),
      postId: postId,
      authorUid: author.uid,
      authorName: author.nickname,
      authorLevel: author.level,
      content: cleaned,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    final comments = _decodeList(prefs.getString(_kComments));
    comments.add(comment.toJson());
    await prefs.setString(_kComments, jsonEncode(comments));

    final posts = _decodeList(prefs.getString(_kPosts));
    for (var i = 0; i < posts.length; i++) {
      final p = CommunityPost.fromJson(posts[i]);
      if (p.id == postId) {
        posts[i] = p.copyWith(commentCount: p.commentCount + 1).toJson();
        break;
      }
    }
    await prefs.setString(_kPosts, jsonEncode(posts));

    if (isFirebaseConfigured) {
      try {
        final token = await _ensureRemoteAuth();
        if (token != null) {
          await _client
              .patch(
                _firestoreDocUri('posts/$postId/comments/${comment.id}'),
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $token',
                },
                body: jsonEncode(
                    {'fields': _toFirestoreFields(comment.toJson())}),
              )
              .timeout(const Duration(seconds: 12));
        }
      } catch (_) {}
    }
    return comment;
  }

  Future<List<CommunityProfile>> fetchPartners({
    String? levelFilter,
    String? excludeUid,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await _seedLocalIfNeeded(prefs);
    final blocked = await getBlockedUids();
    List<CommunityProfile> partners = [];
    if (isFirebaseConfigured) {
      try {
        final token = await _ensureRemoteAuth();
        if (token != null) {
          final res = await _client.get(
            _firestoreDocUri('partners?pageSize=60'),
            headers: {'Authorization': 'Bearer $token'},
          ).timeout(const Duration(seconds: 12));
          if (res.statusCode >= 200 && res.statusCode < 300) {
            final data = jsonDecode(res.body) as Map<String, dynamic>;
            final docs = (data['documents'] as List<dynamic>?) ?? const [];
            partners = docs
                .whereType<Map<String, dynamic>>()
                .map((d) => CommunityProfile.fromJson(_fromFirestoreDoc(d)))
                .toList();
          }
        }
      } catch (_) {}
    }
    if (partners.isEmpty) {
      partners = _decodeList(prefs.getString(_kPartners))
          .map(CommunityProfile.fromJson)
          .toList();
    }
    partners = partners
        .where((p) => !blocked.contains(p.uid) && p.uid != excludeUid)
        .toList();
    if (levelFilter != null &&
        levelFilter.isNotEmpty &&
        levelFilter != 'ALL') {
      partners = partners.where((p) => p.level == levelFilter).toList();
    }
    partners.sort((a, b) => b.lastActiveMs.compareTo(a.lastActiveMs));
    return partners;
  }

  Future<List<DirectMessage>> fetchMessages(String roomId) async {
    final prefs = await SharedPreferences.getInstance();
    final blocked = await getBlockedUids();
    List<DirectMessage> messages = [];
    if (isFirebaseConfigured) {
      try {
        final token = await _ensureRemoteAuth();
        if (token != null) {
          final res = await _client.get(
            _firestoreDocUri('rooms/$roomId/messages?pageSize=100'),
            headers: {'Authorization': 'Bearer $token'},
          ).timeout(const Duration(seconds: 12));
          if (res.statusCode >= 200 && res.statusCode < 300) {
            final data = jsonDecode(res.body) as Map<String, dynamic>;
            final docs = (data['documents'] as List<dynamic>?) ?? const [];
            messages = docs
                .whereType<Map<String, dynamic>>()
                .map((d) => DirectMessage.fromJson(_fromFirestoreDoc(d)))
                .toList();
          }
        }
      } catch (_) {}
    }
    if (messages.isEmpty) {
      messages = _decodeList(prefs.getString(_kMessages))
          .map(DirectMessage.fromJson)
          .where((m) => m.roomId == roomId)
          .toList();
    }
    messages = messages.where((m) => !blocked.contains(m.senderUid)).toList();
    messages.sort((a, b) => a.createdAtMs.compareTo(b.createdAtMs));
    return messages;
  }

  Future<DirectMessage> sendMessage({
    required String roomId,
    required CommunityProfile sender,
    required String content,
  }) async {
    final cleaned = sanitizeText(content, maxLength: 500);
    if (cleaned.isEmpty) {
      throw const FormatException('Message cannot be empty');
    }
    final prefs = await SharedPreferences.getInstance();
    final msg = DirectMessage(
      id: _newId('m'),
      roomId: roomId,
      senderUid: sender.uid,
      senderName: sender.nickname,
      content: cleaned,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    final list = _decodeList(prefs.getString(_kMessages));
    list.add(msg.toJson());
    await prefs.setString(_kMessages, jsonEncode(list));

    if (isFirebaseConfigured) {
      try {
        final token = await _ensureRemoteAuth();
        if (token != null) {
          await _client
              .patch(
                _firestoreDocUri('rooms/$roomId/messages/${msg.id}'),
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $token',
                },
                body: jsonEncode({'fields': _toFirestoreFields(msg.toJson())}),
              )
              .timeout(const Duration(seconds: 12));
        }
      } catch (_) {}
    }
    return msg;
  }
}
