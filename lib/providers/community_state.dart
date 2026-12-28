import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/featured_ranking.dart';
import '../models/published_entry.dart';
import '../models/document_metadata.dart';
import '../data/entry_dao.dart';
import '../models/entry.dart';
import '../services/cloudflare_service.dart';
import '../services/notification_service.dart';

class CommunityState extends ChangeNotifier {
  // Auto-load profile from SharedPreferences immediately on creation.
  // This ensures avatar/username are available before any screen calls loadProfile().
  CommunityState() {
    unawaited(_readProfile());
  }

  final Map<String, PublishedEntry> _feed = {};
  final Map<String, PublishedEntry> _myPosts = {};
  bool _feedLoading = false;
  int _totalUniqueViews = 0;
  int get totalUniqueViews => _totalUniqueViews;
  bool _hasMore = true;
  int _page = 0;
  static const int _pageSize = 20;

  /// The feed as the reader sees it: blocked authors are filtered out
  /// locally (the raw [_feed] cache stays for bookmarks/lookups).
  List<PublishedEntry> get feed =>
      _feed.values.where((e) => !_blockedIds.contains(e.userId)).toList();
  List<PublishedEntry> get myPosts => _myPosts.values.toList(growable: false);
  bool get feedLoading => _feedLoading;
  bool get hasMore => _hasMore;

  // ── Profile cache ──────────────────────────────────────────────────────────
  String? _profileDisplayName;
  String? _profileImagePath;
  String? _profileImageUrl;
  String? _profileBannerPath;
  String? _profileBio;
  String? get profileDisplayName => _profileDisplayName;
  String? get profileImagePath => _profileImagePath;
  String? get profileImageUrl => _profileImageUrl;
  String? get profileBannerPath => _profileBannerPath;
  String? get profileBio => _profileBio;

  Future<void> loadProfile() => _readProfile();

  Future<void> _readProfile() async {
    final prefs = await SharedPreferences.getInstance();
    _profileDisplayName = prefs.getString('communityDisplayName');
    _profileImagePath = prefs.getString('communityProfileImage');
    _profileImageUrl = prefs.getString('communityProfileImageUrl');
    _profileBannerPath = prefs.getString('communityProfileBanner');
    _profileBio = prefs.getString('communityProfileBio');
    notifyListeners();
  }

  Future<void> saveProfile(
      {String? name,
      String? imagePath,
      String? bannerPath,
      String? bio}) async {
    final prefs = await SharedPreferences.getInstance();
    if (name != null) {
      _profileDisplayName = name;
      await prefs.setString('communityDisplayName', name);
    }
    if (imagePath != null) {
      _profileImagePath = imagePath;
      await prefs.setString('communityProfileImage', imagePath);
      notifyListeners();
      // Upload so OTHER users can see this avatar too. This is the piece
      // that was missing before — local paths never left the device.
      final url =
          await CloudflareService.instance.uploadProfileImage(imagePath);
      if (url != null) {
        _profileImageUrl = url;
        await prefs.setString('communityProfileImageUrl', url);
        // Refresh this user's avatar on every record they've already created
        // so old posts/comments/replies show the new photo too.
        await CloudflareService.instance.backfillProfileImageUrl(url);
      }
    }
    if (bannerPath != null) {
      _profileBannerPath = bannerPath;
      await prefs.setString('communityProfileBanner', bannerPath);
    }
    if (bio != null) {
      _profileBio = bio;
      await prefs.setString('communityProfileBio', bio);
    }
    notifyListeners();
  }

  PublishedEntry? _featuredEntry;
  String? _featuredReason;

  PublishedEntry? get featuredEntry => _featuredEntry;
  String? get featuredReason => _featuredReason;

  /// Asks the server for the featured ranking (the same answer for every
  /// viewer). Offline, falls back to the client ranking over the loaded
  /// feed — see lib/models/featured_ranking.dart.
  Future<void> loadFeatured() async {
    try {
      final data = await CloudflareService.instance.getRankedFeatured();
      final hero = data?['hero'];
      if (data != null && hero is Map) {
        final entry = PublishedEntry.fromMap(Map<String, dynamic>.from(hero));
        // A blocked author's piece never takes the hero, even when pinned
        // or scheduled server-side before the block existed.
        if (!_blockedIds.contains(entry.userId)) {
          entry.isOwner = entry.userId == CloudflareService.instance.userId;
          _featuredEntry = entry;
          _featuredReason = data['reason'] as String?;
          notifyListeners();
          return;
        }
      }
    } catch (e) {
      debugPrint('[CommunityState] loadFeatured: $e');
    }
    final pick = pickFeatured(feed);
    _featuredEntry = pick?.entry;
    _featuredReason = pick?.reason;
    notifyListeners();
  }

  // ── Bookmarks ──────────────────────────────────────────────────────────────
  final Set<String> _bookmarkedIds = {};

  /// Bookmarked pieces, most recently saved first. Built from snapshots
  /// (refreshed from the feed when loaded), so a piece saved today is
  /// still here after a restart with no network.
  List<PublishedEntry> get bookmarkedEntries {
    final saved = <(PublishedEntry, int)>[];
    for (final id in _bookmarkedIds) {
      final entry = _entryById(id);
      if (entry == null) continue;
      final date = _snapshots[id]?['saved_at'] as String?;
      saved.add(
          (entry, DateTime.tryParse(date ?? '')?.millisecondsSinceEpoch ?? 0));
    }
    saved.sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final item in saved) item.$1];
  }

  /// Pieces part-way through (3%..97% read), most recently read first —
  /// the "Continue reading" row, for following an ongoing piece back.
  List<(PublishedEntry, double)> get continueReading {
    final out = <(PublishedEntry, double)>[];
    _readProgress.forEach((id, p) {
      if (p >= 0.03 && p <= 0.97) {
        final e = _entryById(id);
        if (e != null) out.add((e, p));
      }
    });
    out.sort((a, b) =>
        (_readLastAt[b.$1.id] ?? 0).compareTo(_readLastAt[a.$1.id] ?? 0));
    return out;
  }

  // ── Saved snapshots + reading progress ─────────────────────────────────────
  // A bookmark used to be only an id, and the Saved list was rebuilt from
  // whichever feed pages happened to be loaded — saved pieces could vanish.
  // Now every save (and every piece opened in the viewer) leaves a snapshot
  // behind in SharedPreferences, so Saved works offline, after a restart,
  // and for pieces that are not in the loaded feed. Snapshots are refreshed
  // from the feed/server whenever they are available.
  static const _kSnapshots = 'saved_snapshots_v1';

  Map<String, Map<String, dynamic>> _snapshots = {};
  Map<String, double> _readProgress = {};
  Map<String, int> _readLastAt = {};
  DateTime? _lastProgressPersist;

  Map<String, dynamic> _snapshotFromEntry(
    PublishedEntry e, {
    String? savedAt,
  }) =>
      {
        'id': e.id,
        'title': e.title,
        'author': e.authorLabel,
        'author_id': e.userId,
        'excerpt': e.preview(160),
        'category': e.category,
        'literary_form': e.literaryForm.name,
        'entry_date': e.entryDate?.toIso8601String(),
        'author_image_url': e.authorImageUrl,
        'created_at': e.createdAt.toIso8601String(),
        'saved_at': savedAt ?? DateTime.now().toIso8601String(),
      };

  PublishedEntry _entryFromSnapshot(Map<String, dynamic> s) => PublishedEntry(
        id: s['id'] as String,
        userId: s['author_id']?.toString() ?? '',
        title: s['title'] as String? ?? '',
        content: s['excerpt'] as String? ?? '',
        category: s['category'] as String?,
        literaryForm: LiteraryForm.fromName(s['literary_form']),
        entryDate: DateTime.tryParse(s['entry_date'] as String? ?? ''),
        displayName: s['author'] as String?,
        isAnonymous: (s['author'] as String? ?? '') == 'Anonymous',
        authorImageUrl: s['author_image_url'] as String?,
        createdAt: DateTime.tryParse(s['created_at'] as String? ?? '') ??
            DateTime.tryParse(s['saved_at'] as String? ?? '') ??
            DateTime.now(),
      );

  /// The best local copy of a piece we have: feed/my-posts entry if loaded,
  /// otherwise its saved snapshot.
  PublishedEntry? _entryById(String entryId) {
    final loaded = _feed[entryId] ?? _myPosts[entryId];
    if (loaded != null) return loaded;
    final snap = _snapshots[entryId];
    return snap == null ? null : _entryFromSnapshot(snap);
  }

  Future<void> _persistSnapshots() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSnapshots, jsonEncode(_snapshots));
  }

  Future<void> loadBookmarks() async {
    final prefs = await SharedPreferences.getInstance();
    _bookmarkedIds.clear();
    final raw = prefs.getString(_kSnapshots);
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          _snapshots = decoded.map((k, v) =>
              MapEntry(k.toString(), Map<String, dynamic>.from(v as Map)));
        }
      } catch (_) {
        _snapshots = {};
      }
    }

    _readProgress = {};
    _readLastAt = {};
    for (final k in prefs.getKeys()) {
      if (k.startsWith('bookmark_') && (prefs.getBool(k) ?? false)) {
        _bookmarkedIds.add(k.substring('bookmark_'.length));
      } else if (k.startsWith('read_progress_')) {
        final v = prefs.getDouble(k);
        if (v != null) _readProgress[k.substring(14)] = v;
      } else if (k.startsWith('read_last_')) {
        final v = prefs.getInt(k);
        if (v != null) _readLastAt[k.substring(10)] = v;
      }
    }

    // Refresh snapshots from the loaded feed where we can.
    var changed = false;
    for (final e in _feed.values) {
      final existing = _snapshots[e.id];
      if (existing != null || _bookmarkedIds.contains(e.id)) {
        _snapshots[e.id] =
            _snapshotFromEntry(e, savedAt: existing?['saved_at'] as String?);
        changed = true;
      }
    }
    // Bookmarks with no snapshot yet (saved before snapshots existed):
    // fetch them so Saved works beyond the loaded feed.
    for (final id in _bookmarkedIds.toList()) {
      if (_snapshots.containsKey(id)) continue;
      try {
        final fetched = await CloudflareService.instance.getPublishedEntry(id);
        if (fetched != null && isBookmarked(id)) {
          _snapshots[id] = _snapshotFromEntry(fetched);
          changed = true;
        }
      } catch (_) {
        // Offline: the id stays bookmarked; its card appears once a
        // snapshot can be fetched or the piece enters the feed.
      }
    }
    if (changed) await _persistSnapshots();
    notifyListeners();
  }

  bool isBookmarked(String entryId) => _bookmarkedIds.contains(entryId);

  /// Sets a bookmark on/off, persists it under the same `bookmark_<id>`
  /// keys the entry viewer has always used, and keeps the saved snapshot
  /// in step. Feed, viewer and the Saved segment all go through here.
  Future<void> setBookmark(String entryId, bool value,
      {PublishedEntry? entry}) async {
    if (value) {
      _bookmarkedIds.add(entryId);
      final source = entry ?? _entryById(entryId);
      if (source != null) {
        final existing = _snapshots[entryId];
        _snapshots[entryId] = _snapshotFromEntry(source,
            savedAt: existing?['saved_at'] as String?);
      }
    } else {
      _bookmarkedIds.remove(entryId);
      _snapshots.remove(entryId);
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('bookmark_$entryId', value);
    await _persistSnapshots();
  }

  Future<void> toggleBookmark(String entryId, {PublishedEntry? entry}) =>
      setBookmark(entryId, !_bookmarkedIds.contains(entryId), entry: entry);

  /// Records reading progress (0..1) for a piece, throttled: at most one
  /// persist every couple of seconds unless the position moved a lot.
  /// Also leaves a snapshot behind so Continue reading can reopen the
  /// piece even if it was never bookmarked or is no longer in the feed.
  void recordProgress(String entryId, double progress,
      {PublishedEntry? entry}) {
    final p = progress.clamp(0.0, 1.0);
    final prev = _readProgress[entryId];
    _readProgress[entryId] = p;
    final now = DateTime.now();
    final timestamp = now.millisecondsSinceEpoch;
    _readLastAt[entryId] = timestamp;
    final needsSnapshot = entry != null && !_snapshots.containsKey(entryId);
    if (needsSnapshot) _snapshots[entryId] = _snapshotFromEntry(entry);
    final movedLittle = prev != null && (p - prev).abs() < 0.01;
    final recent = _lastProgressPersist != null &&
        now.difference(_lastProgressPersist!).inSeconds < 2;
    if (!needsSnapshot && movedLittle && recent) return;
    _lastProgressPersist = now;
    notifyListeners();
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble('read_progress_$entryId', p);
      await prefs.setInt('read_last_$entryId', timestamp);
      if (needsSnapshot) await _persistSnapshots();
    }();
  }

  // ── Blocks ──────────────────────────────────────────────────────────────
  // Blocked authors disappear from the feed, featured hero, comments and
  // replies. The set is stored locally (works offline) and synced to the
  // server when signed in.
  static const _kBlockedIds = 'blocked_ids_v1';

  Set<String> _blockedIds = {};
  Set<String> get blockedIds => _blockedIds;
  bool isBlocked(String userId) => _blockedIds.contains(userId);

  Future<void> _persistBlocks() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kBlockedIds, jsonEncode(_blockedIds.toList()));
  }

  Future<void> loadBlocks() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kBlockedIds);
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _blockedIds = decoded.map((e) => e.toString()).toSet();
        }
      } catch (_) {
        _blockedIds = {};
      }
    }
    notifyListeners();
    // Sync with the server (union: local blocks made offline are kept).
    final serverIds = await CloudflareService.instance.getBlockedIds();
    if (serverIds != null && serverIds.isNotEmpty) {
      _blockedIds = {..._blockedIds, ...serverIds};
      await _persistBlocks();
      notifyListeners();
    }
  }

  Future<void> blockUser(String userId) async {
    if (userId.isEmpty || _blockedIds.contains(userId)) return;
    _blockedIds = {..._blockedIds, userId};
    notifyListeners();
    await _persistBlocks();
    await CloudflareService.instance.blockUser(userId);
  }

  Future<void> unblockUser(String userId) async {
    if (!_blockedIds.contains(userId)) return;
    _blockedIds = _blockedIds.where((id) => id != userId).toSet();
    notifyListeners();
    await _persistBlocks();
    await CloudflareService.instance.unblockUser(userId);
  }

  Future<void> loadFeed({bool refresh = false}) async {
    if (_feedLoading) return;
    if (refresh) {
      _feed.clear();
      _page = 0;
      _hasMore = true;
    }
    if (!_hasMore) return;

    _feedLoading = true;
    notifyListeners();

    try {
      final entries = await CloudflareService.instance.getPublishedEntries(
        page: _page,
        limit: _pageSize,
      );

      await _markViewerState(entries);

      if (entries.length < _pageSize) _hasMore = false;
      _page++;
      for (final entry in entries) {
        _feed[entry.id] = entry;
      }
    } catch (e) {
      debugPrint('[CommunityState] loadFeed: $e');
    }

    _feedLoading = false;
    notifyListeners();
  }

  Future<void> _markViewerState(List<PublishedEntry> entries,
      {bool mine = false}) async {
    final api = CloudflareService.instance;
    final id = api.userId;
    if (id == null || entries.isEmpty) return;
    final clapped =
        await api.getClappedEntryIds([for (final e in entries) e.id]);
    for (final entry in entries) {
      entry.hasClapped = clapped.contains(entry.id);
      entry.isOwner = mine || entry.userId == id;
    }
  }

  Future<void> loadMyPosts() async {
    final api = CloudflareService.instance;
    try {
      final entries = await api.getMyPublishedEntries();
      await _markViewerState(entries, mine: true);
      final id = api.userId;
      _totalUniqueViews = id != null && entries.isNotEmpty
          ? await api.getTotalUniqueViewsByUser(id)
          : 0;
      _myPosts.clear();
      for (final entry in entries) {
        _myPosts[entry.id] = entry;
      }
    } catch (e) {
      debugPrint('[CommunityState] loadMyPosts: $e');
    }
    notifyListeners();
  }

  Future<bool> publishEntry({
    required Entry entry,
    bool isAnonymous = false,
    String? displayName,
    String? category,
  }) async {
    try {
      await CloudflareService.instance.publishEntry(
        entry: entry,
        isAnonymous: isAnonymous,
        displayName: displayName,
        category: category,
        profileImageUrl: _profileImageUrl,
      );
      try {
        await EntryDao.instance.setPublishedRevision(
          entry.id,
          entry.document.revision,
        );
      } catch (_) {
        debugPrint(
          '[CommunityState] Could not save the local publication status.',
        );
      }
      await loadFeed(refresh: true);
      await loadMyPosts();
      // First publish is the moment notifications start to make sense, so
      // this is where the permission is asked for (a no-op if already set).
      unawaited(NotificationService.instance.requestPermission());
      return true;
    } catch (e) {
      debugPrint('[CommunityState] publishEntry: $e');
      return false;
    }
  }

  Future<void> toggleClap(String entryId) async {
    final api = CloudflareService.instance;
    final copies = <PublishedEntry?>{_feed[entryId], _myPosts[entryId]}
        .whereType<PublishedEntry>()
        .toList();
    // A private reader may open a publication before the feed loads.
    final wasClapped = copies.isEmpty
        ? (await api.getClappedEntryIds([entryId])).contains(entryId)
        : copies.first.hasClapped;
    final previous = [
      for (final entry in copies) (entry, entry.hasClapped, entry.clapCount)
    ];
    for (final entry in copies) {
      entry.hasClapped = !wasClapped;
      entry.clapCount =
          (entry.clapCount + (wasClapped ? -1 : 1)).clamp(0, 999999);
    }
    _patchReflectionClapCount(entryId, wasClapped);
    notifyListeners();
    try {
      if (wasClapped) {
        await api.removeClap(entryId);
      } else {
        await api.clapEntry(entryId);
      }
    } catch (_) {
      for (final (entry, clapped, count) in previous) {
        entry.hasClapped = clapped;
        entry.clapCount = count;
      }
      _patchReflectionClapCount(entryId, !wasClapped);
      notifyListeners();
    }
  }

  Future<bool> sendReply(String id, String body, {required bool anonymous}) {
    final api = CloudflareService.instance;
    return api.addReflectionReply(
      reflectionId: id,
      body: body,
      isAnonymous: anonymous,
      displayName: anonymous
          ? null
          : _profileDisplayName ?? api.userEmail?.split('@').first,
      profileImageUrl: anonymous ? null : _profileImageUrl,
    );
  }

  Future<void> deletePost(String entryId) async {
    try {
      if (!await CloudflareService.instance.withdrawPublication(entryId)) {
        return;
      }
      await EntryDao.instance.setPublishedRevision(entryId, null);
      _myPosts.remove(entryId);
      _feed.remove(entryId);
      notifyListeners();
    } catch (e) {
      debugPrint('[CommunityState] deletePost: $e');
    }
  }

  // ── Write Backs / Reflections ──────────────────────────────────────────────

  List<Map<String, dynamic>> _receivedWriteBacks = [];
  bool _writeBacksLoading = false;

  List<Map<String, dynamic>> get receivedWriteBacks => _receivedWriteBacks;
  bool get writeBacksLoading => _writeBacksLoading;

  Future<void> loadReceivedWriteBacks() async {
    _writeBacksLoading = true;
    notifyListeners();
    _receivedWriteBacks =
        await CloudflareService.instance.getReceivedWriteBacks();
    _writeBacksLoading = false;
    notifyListeners();
  }

  Future<bool> submitWriteBack(Map<String, dynamic> map) async {
    try {
      final ok = await CloudflareService.instance.submitWriteBack(map);
      if (ok) {
        loadFeed(refresh: true);
        loadReceivedWriteBacks();
      }
      return ok;
    } catch (e) {
      debugPrint('[CommunityState] submitWriteBack: $e');
      return false;
    }
  }

  Future<bool> deleteWriteBack(String id) async {
    final ok = await CloudflareService.instance.deleteWriteBack(id);
    if (ok) {
      _receivedWriteBacks.removeWhere((r) => r['id'] == id);
      _feed.remove(id);
      notifyListeners();
    }
    return ok;
  }

  Future<void> toggleReflectionClap(
      String reflectionId, bool wasClapped) async {
    try {
      if (wasClapped) {
        await CloudflareService.instance.removeReflectionClap(reflectionId);
      } else {
        await CloudflareService.instance.clapReflection(reflectionId);
      }
      _patchReflectionClapCount(reflectionId, wasClapped);
      notifyListeners();
    } catch (e) {
      debugPrint('[CommunityState] toggleReflectionClap: $e');
    }
  }

  void _patchReflectionClapCount(String id, bool wasClapped) {
    final index = _receivedWriteBacks.indexWhere((r) => r['id'] == id);
    if (index < 0) return;
    final reply = _receivedWriteBacks[index];
    final count = reply['clap_count'] as int? ?? 0;
    _receivedWriteBacks[index] = {
      ...reply,
      'clap_count': wasClapped ? (count - 1).clamp(0, 999999) : count + 1,
    };
  }
}
