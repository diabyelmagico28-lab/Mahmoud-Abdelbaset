import 'package:flutter/material.dart';

import '../models/community_models.dart';
import '../services/community_service.dart';
import '../state/app_state.dart';

class CommunityScreen extends StatefulWidget {
  final AppState appState;
  final CommunityService? service;

  const CommunityScreen({
    super.key,
    required this.appState,
    this.service,
  });

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen>
    with SingleTickerProviderStateMixin {
  late final CommunityService _service = widget.service ?? CommunityService();
  late final TabController _tabs = TabController(length: 2, vsync: this);
  final TextEditingController _postCtrl = TextEditingController();

  CommunityProfile? _profile;
  List<CommunityPost> _posts = [];
  List<CommunityProfile> _partners = [];
  String _levelFilter = 'ALL';
  bool _needsCorrection = false;
  bool _loading = true;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _postCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    final profile = await _service.getOrCreateProfile(
      defaultLevel: widget.appState.activeLevel,
    );
    final posts = await _service.fetchPosts(levelFilter: _levelFilter);
    final partners = await _service.fetchPartners(
      levelFilter: _levelFilter,
      excludeUid: profile.uid,
    );
    if (!mounted) return;
    setState(() {
      _profile = profile;
      _posts = posts;
      _partners = partners;
      _loading = false;
    });
  }

  Future<void> _submitPost() async {
    final profile = _profile;
    final text = CommunityService.sanitizeText(_postCtrl.text);
    if (profile == null || text.isEmpty || _submitting) return;
    setState(() => _submitting = true);
    try {
      await _service.createPost(
        author: profile,
        content: text,
        needsCorrection: _needsCorrection,
        level: _levelFilter == 'ALL' ? profile.level : _levelFilter,
      );
      _postCtrl.clear();
      if (!mounted) return;
      setState(() => _needsCorrection = false);
      await _loadAll();
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _toggleLike(CommunityPost post) async {
    final profile = _profile;
    if (profile == null) return;
    await _service.toggleLike(postId: post.id, uid: profile.uid);
    final posts = await _service.fetchPosts(levelFilter: _levelFilter);
    if (!mounted) return;
    setState(() => _posts = posts);
  }

  Future<void> _showReportDialog(String targetType, String targetId) async {
    String reason = 'محتوى غير لائق';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: const Text('إبلاغ عن محتوى'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final opt in [
                'محتوى غير لائق',
                'إزعاج أو رسائل عشوائية',
                'بيانات شخصية / خصوصية',
              ])
                RadioListTile<String>(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: opt,
                  groupValue: reason,
                  title: Text(opt),
                  onChanged: (v) {
                    if (v != null) setDialog(() => reason = v);
                  },
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('إرسال'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      await _service.reportContent(
        targetType: targetType,
        targetId: targetId,
        reason: reason,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم إرسال البلاغ بنجاح')),
      );
    }
  }

  Future<void> _blockUser(String uid, String name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حظر المستخدم'),
        content: Text('هل تريد حظر "$name" وإخفاء منشوراته ورسائله؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حظر'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _service.blockUser(uid);
      await _loadAll();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تم حظر $name')),
      );
    }
  }

  Future<void> _editProfile() async {
    final current = _profile;
    if (current == null) return;
    final nameCtrl = TextEditingController(text: current.nickname);
    final bioCtrl = TextEditingController(text: current.bio);
    String level = current.level;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: const Text('ملفي في المجتمع'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  maxLength: 32,
                  decoration: const InputDecoration(
                    labelText: 'الاسم المستعار',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: level,
                  decoration: const InputDecoration(
                    labelText: 'المستوى',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final l in kCommunityLevels)
                      DropdownMenuItem(value: l, child: Text(l)),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialog(() => level = v);
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: bioCtrl,
                  maxLength: 140,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'نبذة قصيرة',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      final updated = await _service.saveProfile(
        current.copyWith(
          nickname: nameCtrl.text,
          level: level,
          bio: bioCtrl.text,
        ),
      );
      if (mounted) {
        setState(() => _profile = updated);
      }
    }
    nameCtrl.dispose();
    bioCtrl.dispose();
  }

  Future<void> _openComments(CommunityPost post) async {
    final profile = _profile;
    if (profile == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _CommentsSheet(
        post: post,
        profile: profile,
        service: _service,
        onReport: _showReportDialog,
        onBlock: _blockUser,
      ),
    );
    final posts = await _service.fetchPosts(levelFilter: _levelFilter);
    if (mounted) setState(() => _posts = posts);
  }

  Widget _buildLevelFilter() {
    final items = ['ALL', ...kCommunityLevels];
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (_, i) {
          final item = items[i];
          final selected = _levelFilter == item;
          return ChoiceChip(
            label: Text(item == 'ALL' ? 'الكل' : item),
            selected: selected,
            onSelected: (_) {
              setState(() => _levelFilter = item);
              _loadAll();
            },
          );
        },
      ),
    );
  }

  Widget _buildPreviewBanner() {
    if (_service.isFirebaseConfigured) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: Colors.amber.withValues(alpha: 0.18),
      child: const Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 18),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'وضع المعاينة المحلي — اربط Firebase Spark المجاني للمشاركة الحية.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeedTab() {
    final myUid = _profile?.uid ?? '';
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _postCtrl,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    hintText: 'اكتب جملة بالألمانية أو سؤالًا لمستواك...',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    FilterChip(
                      label: const Text('طلب تصحيح (Korrektur)'),
                      selected: _needsCorrection,
                      onSelected: (v) => setState(() => _needsCorrection = v),
                    ),
                    FilledButton.icon(
                      onPressed: _submitting ? null : _submitPost,
                      icon: const Icon(Icons.send_rounded, size: 18),
                      label: const Text('نشر'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (_posts.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('لا توجد منشورات في هذا المستوى بعد.')),
          )
        else
          for (final post in _posts)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 16,
                          child: Text(post.level,
                              style: const TextStyle(fontSize: 11)),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                post.authorName,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600),
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (post.needsCorrection)
                                const Text(
                                  'Korrektur',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.deepOrange,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (post.authorUid != myUid)
                          PopupMenuButton<String>(
                            onSelected: (action) {
                              if (action == 'report') {
                                _showReportDialog('post', post.id);
                              } else if (action == 'block') {
                                _blockUser(post.authorUid, post.authorName);
                              }
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'report',
                                child: Text('إبلاغ (Report)'),
                              ),
                              PopupMenuItem(
                                value: 'block',
                                child: Text('حظر (Block)'),
                              ),
                            ],
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(post.content),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          onPressed: () => _toggleLike(post),
                          icon: Icon(
                            post.likedBy.contains(myUid)
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            size: 18,
                          ),
                          label: Text('${post.likedBy.length}'),
                        ),
                        TextButton.icon(
                          onPressed: () => _openComments(post),
                          icon: const Icon(Icons.comment_outlined, size: 18),
                          label: Text('${post.commentCount}'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildPartnersTab() {
    final profile = _profile;
    if (_partners.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('لا يوجد شركاء متاحون في هذا المستوى حاليًا.'),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      itemCount: _partners.length,
      itemBuilder: (_, i) {
        final partner = _partners[i];
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: CircleAvatar(
              child: Text(partner.level, style: const TextStyle(fontSize: 12)),
            ),
            title: Text(
              partner.nickname,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: partner.bio.isEmpty
                ? null
                : Text(
                    partner.bio,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
            trailing: const Icon(Icons.chat_bubble_outline_rounded),
            onTap: profile == null
                ? null
                : () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => CommunityChatScreen(
                          me: profile,
                          partner: partner,
                          service: _service,
                        ),
                      ),
                    ).then((_) => _loadAll()),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('مجتمع المتعلمين'),
        actions: [
          IconButton(
            tooltip: 'الملف الشخصي',
            icon: const Icon(Icons.person_outline_rounded),
            onPressed: _editProfile,
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'الخلاصة'),
            Tab(text: 'شركاء الممارسة'),
          ],
        ),
      ),
      body: Column(
        children: [
          _buildPreviewBanner(),
          const SizedBox(height: 6),
          _buildLevelFilter(),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(
                    controller: _tabs,
                    children: [
                      _buildFeedTab(),
                      _buildPartnersTab(),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _CommentsSheet extends StatefulWidget {
  final CommunityPost post;
  final CommunityProfile profile;
  final CommunityService service;
  final Future<void> Function(String targetType, String targetId) onReport;
  final Future<void> Function(String uid, String name) onBlock;

  const _CommentsSheet({
    required this.post,
    required this.profile,
    required this.service,
    required this.onReport,
    required this.onBlock,
  });

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  final TextEditingController _ctrl = TextEditingController();
  List<CommunityComment> _comments = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final comments = await widget.service.fetchComments(widget.post.id);
    if (!mounted) return;
    setState(() {
      _comments = comments;
      _loading = false;
    });
  }

  Future<void> _send() async {
    final text = CommunityService.sanitizeText(_ctrl.text, maxLength: 350);
    if (text.isEmpty) return;
    await widget.service.addComment(
      postId: widget.post.id,
      author: widget.profile,
      content: text,
    );
    _ctrl.clear();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 12, 12, bottom + 12),
      child: SizedBox(
        height: 360,
        child: Column(
          children: [
            const Text('التعليقات والتصحيحات',
                style: TextStyle(fontWeight: FontWeight.w700)),
            const Divider(),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _comments.isEmpty
                      ? const Center(child: Text('لا توجد تعليقات بعد.'))
                      : ListView.builder(
                          itemCount: _comments.length,
                          itemBuilder: (_, i) {
                            final c = _comments[i];
                            return ListTile(
                              dense: true,
                              title: Text('${c.authorName} · ${c.authorLevel}'),
                              subtitle: Text(c.content),
                              trailing: c.authorUid == widget.profile.uid
                                  ? null
                                  : IconButton(
                                      icon: const Icon(Icons.flag_outlined,
                                          size: 18),
                                      onPressed: () =>
                                          widget.onReport('comment', c.id),
                                    ),
                            );
                          },
                        ),
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    decoration: const InputDecoration(
                      hintText: 'أضف تعليقًا أو تصحيحًا...',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.send_rounded),
                  onPressed: _send,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class CommunityChatScreen extends StatefulWidget {
  final CommunityProfile me;
  final CommunityProfile partner;
  final CommunityService service;

  const CommunityChatScreen({
    super.key,
    required this.me,
    required this.partner,
    required this.service,
  });

  @override
  State<CommunityChatScreen> createState() => _CommunityChatScreenState();
}

class _CommunityChatScreenState extends State<CommunityChatScreen> {
  final TextEditingController _ctrl = TextEditingController();
  late final String _roomId =
      CommunityService.chatRoomId(widget.me.uid, widget.partner.uid);
  List<DirectMessage> _messages = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await widget.service.fetchMessages(_roomId);
    if (!mounted) return;
    setState(() {
      _messages = list;
      _loading = false;
    });
  }

  Future<void> _send() async {
    final text = CommunityService.sanitizeText(_ctrl.text);
    if (text.isEmpty) return;
    await widget.service.sendMessage(
      roomId: _roomId,
      sender: widget.me,
      content: text,
    );
    _ctrl.clear();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.partner.nickname} (${widget.partner.level})'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (action) async {
              if (action == 'report') {
                await widget.service.reportContent(
                  targetType: 'user',
                  targetId: widget.partner.uid,
                  reason: 'سلوك غير لائق في المحادثة',
                );
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('تم إرسال البلاغ بنجاح')),
                );
              } else if (action == 'block') {
                await widget.service.blockUser(widget.partner.uid);
                if (!context.mounted) return;
                Navigator.pop(context);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'report', child: Text('إبلاغ (Report)')),
              PopupMenuItem(value: 'block', child: Text('حظر (Block)')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _messages.isEmpty
                    ? const Center(child: Text('ابدأ المحادثة بالألمانية!'))
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: _messages.length,
                        itemBuilder: (_, i) {
                          final m = _messages[i];
                          final isMe = m.senderUid == widget.me.uid;
                          return Align(
                            alignment: isMe
                                ? AlignmentDirectional.centerEnd
                                : AlignmentDirectional.centerStart,
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              constraints: const BoxConstraints(maxWidth: 260),
                              decoration: BoxDecoration(
                                color: isMe
                                    ? Theme.of(context)
                                        .colorScheme
                                        .primaryContainer
                                    : Theme.of(context)
                                        .colorScheme
                                        .surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Text(m.content),
                            ),
                          );
                        },
                      ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      maxLength: 500,
                      decoration: const InputDecoration(
                        hintText: 'اكتب رسالة...',
                        counterText: '',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.send_rounded),
                    onPressed: _send,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
