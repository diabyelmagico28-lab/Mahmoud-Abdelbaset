const List<String> kCommunityLevels = ['A1', 'A2', 'B1', 'B2', 'C1', 'C2'];

class CommunityProfile {
  final String uid;
  final String nickname;
  final String level;
  final String bio;
  final int lastActiveMs;

  const CommunityProfile({
    required this.uid,
    required this.nickname,
    required this.level,
    this.bio = '',
    this.lastActiveMs = 0,
  });

  CommunityProfile copyWith({
    String? uid,
    String? nickname,
    String? level,
    String? bio,
    int? lastActiveMs,
  }) =>
      CommunityProfile(
        uid: uid ?? this.uid,
        nickname: nickname ?? this.nickname,
        level: level ?? this.level,
        bio: bio ?? this.bio,
        lastActiveMs: lastActiveMs ?? this.lastActiveMs,
      );

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'nickname': nickname,
        'level': level,
        'bio': bio,
        'lastActiveMs': lastActiveMs,
      };

  factory CommunityProfile.fromJson(Map<String, dynamic> json) =>
      CommunityProfile(
        uid: (json['uid'] ?? '').toString(),
        nickname: (json['nickname'] ?? 'Learner').toString(),
        level: (json['level'] ?? 'A1').toString(),
        bio: (json['bio'] ?? '').toString(),
        lastActiveMs: (json['lastActiveMs'] as num?)?.toInt() ?? 0,
      );
}

class CommunityPost {
  final String id;
  final String authorUid;
  final String authorName;
  final String level;
  final String content;
  final bool needsCorrection;
  final int createdAtMs;
  final List<String> likedBy;
  final int commentCount;

  const CommunityPost({
    required this.id,
    required this.authorUid,
    required this.authorName,
    required this.level,
    required this.content,
    this.needsCorrection = false,
    required this.createdAtMs,
    this.likedBy = const [],
    this.commentCount = 0,
  });

  CommunityPost copyWith({
    List<String>? likedBy,
    int? commentCount,
  }) =>
      CommunityPost(
        id: id,
        authorUid: authorUid,
        authorName: authorName,
        level: level,
        content: content,
        needsCorrection: needsCorrection,
        createdAtMs: createdAtMs,
        likedBy: likedBy ?? this.likedBy,
        commentCount: commentCount ?? this.commentCount,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'authorUid': authorUid,
        'authorName': authorName,
        'level': level,
        'content': content,
        'needsCorrection': needsCorrection,
        'createdAtMs': createdAtMs,
        'likedBy': likedBy,
        'commentCount': commentCount,
      };

  factory CommunityPost.fromJson(Map<String, dynamic> json) => CommunityPost(
        id: (json['id'] ?? '').toString(),
        authorUid: (json['authorUid'] ?? '').toString(),
        authorName: (json['authorName'] ?? 'Learner').toString(),
        level: (json['level'] ?? 'A1').toString(),
        content: (json['content'] ?? '').toString(),
        needsCorrection: json['needsCorrection'] == true,
        createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
        likedBy: (json['likedBy'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
        commentCount: (json['commentCount'] as num?)?.toInt() ?? 0,
      );
}

class CommunityComment {
  final String id;
  final String postId;
  final String authorUid;
  final String authorName;
  final String authorLevel;
  final String content;
  final int createdAtMs;

  const CommunityComment({
    required this.id,
    required this.postId,
    required this.authorUid,
    required this.authorName,
    required this.authorLevel,
    required this.content,
    required this.createdAtMs,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'postId': postId,
        'authorUid': authorUid,
        'authorName': authorName,
        'authorLevel': authorLevel,
        'content': content,
        'createdAtMs': createdAtMs,
      };

  factory CommunityComment.fromJson(Map<String, dynamic> json) =>
      CommunityComment(
        id: (json['id'] ?? '').toString(),
        postId: (json['postId'] ?? '').toString(),
        authorUid: (json['authorUid'] ?? '').toString(),
        authorName: (json['authorName'] ?? 'Learner').toString(),
        authorLevel: (json['authorLevel'] ?? 'A1').toString(),
        content: (json['content'] ?? '').toString(),
        createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      );
}

class DirectMessage {
  final String id;
  final String roomId;
  final String senderUid;
  final String senderName;
  final String content;
  final int createdAtMs;

  const DirectMessage({
    required this.id,
    required this.roomId,
    required this.senderUid,
    required this.senderName,
    required this.content,
    required this.createdAtMs,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'roomId': roomId,
        'senderUid': senderUid,
        'senderName': senderName,
        'content': content,
        'createdAtMs': createdAtMs,
      };

  factory DirectMessage.fromJson(Map<String, dynamic> json) => DirectMessage(
        id: (json['id'] ?? '').toString(),
        roomId: (json['roomId'] ?? '').toString(),
        senderUid: (json['senderUid'] ?? '').toString(),
        senderName: (json['senderName'] ?? 'Learner').toString(),
        content: (json['content'] ?? '').toString(),
        createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      );
}
