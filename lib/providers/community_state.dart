import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/featured_ranking.dart';
import '../models/published_entry.dart';
import '../models/document_metadata.dart';
import '../data/entry_dao.dart';
import '../models/community_comment.dart';
import '../models/entry.dart';
import '../services/cloudflare_service.dart';
import '../services/notification_service.dart';

class CommunityState extends ChangeNotifier {
  // Auto-load profile from SharedPreferences immediately on creation.
  // This ensures avatar/username are available before any screen calls loadProfile().
  CommunityState() {
    SharedPreferences.getInstance().then((prefs) {
      _profileDisplayName = prefs.getString('communityDisplayName');
      _profileImagePath = prefs.getString('communityProfileImage');
      _profileBannerPath = prefs.getString('communityProfileBanner');
      _profileBio = prefs.getString('communityProfileBio');
      notifyListeners();
    });
  }

  List<PublishedEntry> _feed = [];
  List<PublishedEntry> _myPosts = [];
  bool _feedLoading = false;
  bool _myPostsLoading = false;
  int _totalUniqueViews = 0;
  int get totalUniqueViews => _totalUniqueViews;
  bool _hasMore = true;
  int _page = 0;
  static const int _pageSize = 20;
  String? _error;

  /// The feed as the reader sees it: blocked authors are filtered out
  /// locally (the raw [_feed] cache stays for bookmarks/lookups).
  List<PublishedEntry> get feed =>
      _feed.where((e) => !_blockedIds.contains(e.userId)).toList();
  List<PublishedEntry> get myPosts => _myPosts;
  bool get feedLoading => _feedLoading;
  bool get myPostsLoading => _myPostsLoading;
  bool get hasMore => _hasMore;
  String? get error => _error;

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

  Future<void> loadProfile() async {
    final prefs = await SharedPreferences.getInstance();
    _profileDisplayName = prefs.getString('communityDisplayName');
    _profileImagePath = prefs.getString('communityProfileImage');
    _profileImageUrl = prefs.getString('communityProfileImageUrl');
    _profileBannerPath = prefs.getString('communityProfileBanner');
    _profileBio = prefs.getString('communityProfileBio');
    notifyListeners();
  }

  Future<void> saveProfile({String? name, String? imagePath, String? bannerPath, String? bio}) async {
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
      final url = await CloudflareService.instance.uploadProfileImage(imagePath);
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

  // ── Featured entry — fully automatic, never user-controlled ────────────────
  // There is no manual pin anymore. See lib/models/featured_ranking.dart for
  // the ranking used to pick it — same formula every visitor sees, so the
  // featured slot is always filled whenever there's at least one entry.

  PublishedEntry? _featuredEntry;
  String? _featuredReason;
  List<PublishedEntry> _featuredItems = [];

  PublishedEntry? get featuredEntry => _featuredEntry;
  String? get featuredReason => _featuredReason;
  List<PublishedEntry> get featuredItems => _featuredItems;

  /// Asks the server for the featured ranking (the same answer for every
  /// viewer). Offline, falls back to the client ranking over the loaded
  /// feed — see lib/models/featured_ranking.dart.
  Future<void> loadFeatured() async {
    try {
      final data = await CloudflareService.instance.getRankedFeatured();
      final hero = data?['hero'];
      if (data != null && hero is Map) {
        final entry =
            PublishedEntry.fromMap(Map<String, dynamic>.from(hero));
        // A blocked author's piece never takes the hero, even when pinned
        // or scheduled server-side before the block existed.
        if (!_blockedIds.contains(entry.userId)) {
          entry.isOwner = entry.userId == CloudflareService.instance.userId;
          _featuredEntry = entry;
          _featuredReason = data['reason'] as String?;
          final items = data['items'];
          if (items is List) {
            _featuredItems = items
                .whereType<Map>()
                .where((m) =>
                    !_blockedIds.contains(m['user_id']?.toString() ?? ''))
                .map((m) => PublishedEntry.fromMap(
                    Map<String, dynamic>.from(m)))
                .toList();
          }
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
    _featuredItems =
        rankFeatured(feed).map((p) => p.entry).toList(growable: false);
    notifyListeners();
  }

  // ── Bookmarks ──────────────────────────────────────────────────────────────
  List<String> _bookmarkedIds = [];
  List<String> get bookmarkedIds => _bookmarkedIds;

  /// Bookmarked pieces, most recently saved first. Built from snapshots
  /// (refreshed from the feed when loaded), so a piece saved today is
  /// still here after a restart with no network.
  List<PublishedEntry> get bookmarkedEntries {
    final entries = <PublishedEntry>[];
    for (final id in _bookmarkedIds) {
      final e = entryById(id);
      if (e != null) entries.add(e);
    }
    int savedMillis(PublishedEntry e) =>
        DateTime.tryParse(
            _snapshots[e.id]?['saved_at'] as String? ?? '')?.millisecondsSinceEpoch ??
        0;
    entries.sort((a, b) => savedMillis(b).compareTo(savedMillis(a)));
    return entries;
  }

  /// Pieces part-way through (3%..97% read), most recently read first —
  /// the "Continue reading" row, for following an ongoing piece back.
  List<(PublishedEntry, double)> get continueReading {
    final out = <(PublishedEntry, double)>[];
    _readProgress.forEach((id, p) {
      if (p >= 0.03 && p <= 0.97) {
        final e = entryById(id);
        if (e != null) out.add((e, p));
      }
    });
    out.sort((a, b) => (_readLastAt[b.$1.id] ?? 0)
        .compareTo(_readLastAt[a.$1.id] ?? 0));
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

  Map<String, double> get readProgress => _readProgress;
  Map<String, int> get readLastAt => _readLastAt;

  Map<String, dynamic> _snapshotFromEntry(
    PublishedEntry e, {
    String? savedAt,
  }) => {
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
    createdAt:
        DateTime.tryParse(s['created_at'] as String? ?? '') ??
        DateTime.tryParse(s['saved_at'] as String? ?? '') ??
        DateTime.now(),
  );

  /// The best local copy of a piece we have: feed/my-posts entry if loaded,
  /// otherwise its saved snapshot.
  PublishedEntry? entryById(String entryId) {
    for (final e in _feed) {
      if (e.id == entryId) return e;
    }
    for (final e in _myPosts) {
      if (e.id == entryId) return e;
    }
    final snap = _snapshots[entryId];
    return snap == null ? null : _entryFromSnapshot(snap);
  }

  Future<void> _persistSnapshots() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSnapshots, jsonEncode(_snapshots));
  }

  Future<void> loadBookmarks() async {
    final prefs = await SharedPreferences.getInstance();
    _bookmarkedIds = prefs
        .getKeys()
        .where((k) =>
            k.startsWith('bookmark_') && (prefs.getBool(k) ?? false))
        .map((k) => k.replaceFirst('bookmark_', ''))
        .toList();

    final raw = prefs.getString(_kSnapshots);
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          _snapshots = decoded.map((k, v) => MapEntry(
              k.toString(), Map<String, dynamic>.from(v as Map)));
        }
      } catch (_) {
        _snapshots = {};
      }
    }

    _readProgress = {};
    _readLastAt = {};
    for (final k in prefs.getKeys()) {
      if (k.startsWith('read_progress_')) {
        final v = prefs.getDouble(k);
        if (v != null) _readProgress[k.substring(14)] = v;
      } else if (k.startsWith('read_last_')) {
        final v = prefs.getInt(k);
        if (v != null) _readLastAt[k.substring(10)] = v;
      }
    }

    // Refresh snapshots from the loaded feed where we can.
    var changed = false;
    for (final e in _feed) {
      final existing = _snapshots[e.id];
      if (existing != null || _bookmarkedIds.contains(e.id)) {
        _snapshots[e.id] = _snapshotFromEntry(e,
            savedAt: existing?['saved_at'] as String?);
        changed = true;
      }
    }
    // Bookmarks with no snapshot yet (saved before snapshots existed):
    // fetch them so Saved works beyond the loaded feed.
    for (final id in _bookmarkedIds) {
      if (_snapshots.containsKey(id)) continue;
      try {
        final fetched =
            await CloudflareService.instance.getPublishedEntry(id);
        if (fetched != null) {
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
    if (value && !_bookmarkedIds.contains(entryId)) {
      _bookmarkedIds = [..._bookmarkedIds, entryId];
    } else if (!value) {
      _bookmarkedIds = _bookmarkedIds.where((id) => id != entryId).toList();
    }
    if (value) {
      final source = entry ?? entryById(entryId);
      if (source != null) {
        final existing = _snapshots[entryId];
        _snapshots[entryId] = _snapshotFromEntry(source,
            savedAt: existing?['saved_at'] as String?);
      }
    } else {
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
    _readLastAt[entryId] = DateTime.now().millisecondsSinceEpoch;
    if (entry != null && !_snapshots.containsKey(entryId)) {
      _snapshots[entryId] = _snapshotFromEntry(entry);
    }
    final now = DateTime.now();
    final movedLittle = prev != null && (p - prev).abs() < 0.01;
    final recent = _lastProgressPersist != null &&
        now.difference(_lastProgressPersist!).inSeconds < 2;
    if (movedLittle && recent) return;
    _lastProgressPersist = now;
    notifyListeners();
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble('read_progress_$entryId', p);
      await prefs.setInt('read_last_$entryId', _readLastAt[entryId]!);
      await _persistSnapshots();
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
    final serverIds =
        await CloudflareService.instance.getBlockedIds();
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
      _feed = [];
      _page = 0;
      _hasMore = true;
      _error = null;
    }
    if (!_hasMore) return;

    _feedLoading = true;
    notifyListeners();

    try {
      final entries = await CloudflareService.instance.getPublishedEntries(
        page: _page,
        limit: _pageSize,
      );

      final userId = CloudflareService.instance.userId;
      if (userId != null && entries.isNotEmpty) {
        final clappedIds = await CloudflareService.instance.getClappedEntryIds(
          entries.map((e) => e.id).toList(),
        );
        for (final e in entries) {
          e.hasClapped = clappedIds.contains(e.id);
          e.isOwner = e.userId == userId;
        }
      }

      if (entries.length < _pageSize) _hasMore = false;
      _page++;
      _feed.addAll(entries);
    } catch (e) {
      _error = e.toString();
      debugPrint('[CommunityState] loadFeed: $e');
    }

    _feedLoading = false;
    notifyListeners();
  }

  Future<void> loadMyPosts() async {
    _myPostsLoading = true;
    notifyListeners();

    try {
      _myPosts = await CloudflareService.instance.getMyPublishedEntries();
      final userId = CloudflareService.instance.userId;
      if (userId != null && _myPosts.isNotEmpty) {
        final clappedIds = await CloudflareService.instance.getClappedEntryIds(
          _myPosts.map((e) => e.id).toList(),
        );
        for (final e in _myPosts) {
          e.hasClapped = clappedIds.contains(e.id);
          e.isOwner = true;
        }
        _totalUniqueViews =
            await CloudflareService.instance.getTotalUniqueViewsByUser(userId);
      }
    } catch (e) {
      debugPrint('[CommunityState] loadMyPosts: $e');
    }

    _myPostsLoading = false;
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
    final feedIdx = _feed.indexWhere((e) => e.id == entryId);
    final myIdx = _myPosts.indexWhere((e) => e.id == entryId);

    // Determine current clapped state from whichever cache holds it; if this
    // entry isn't cached anywhere (e.g. opened directly from the homescreen
    // reader, which never loads the feed), fall back to querying the backend
    // directly so the toggle still actually persists instead of silently
    // no-op'ing (this was the bug: it used to return early here).
    bool wasClapped;
    if (feedIdx != -1) {
      wasClapped = _feed[feedIdx].hasClapped;
    } else if (myIdx != -1) {
      wasClapped = _myPosts[myIdx].hasClapped;
    } else {
      final clapped =
          await CloudflareService.instance.getClappedEntryIds([entryId]);
      wasClapped = clapped.contains(entryId);
    }

    if (feedIdx != -1) {
      _feed[feedIdx].hasClapped = !wasClapped;
      _feed[feedIdx].clapCount =
          (_feed[feedIdx].clapCount + (wasClapped ? -1 : 1)).clamp(0, 999999);
    }
    if (myIdx != -1) {
      _myPosts[myIdx].hasClapped = !wasClapped;
      _myPosts[myIdx].clapCount =
          (_myPosts[myIdx].clapCount + (wasClapped ? -1 : 1)).clamp(0, 999999);
    }
    notifyListeners();

    _patchReflectionClapCount(entryId, wasClapped);

    try {
      if (wasClapped) {
        await CloudflareService.instance.removeClap(entryId);
      } else {
        await CloudflareService.instance.clapEntry(entryId);
      }
    } catch (e) {
      // Revert on failure
      if (feedIdx != -1) {
        _feed[feedIdx].hasClapped = wasClapped;
        _feed[feedIdx].clapCount =
            (_feed[feedIdx].clapCount + (wasClapped ? 1 : -1)).clamp(0, 999999);
      }
      if (myIdx != -1) {
        _myPosts[myIdx].hasClapped = wasClapped;
        _myPosts[myIdx].clapCount =
            (_myPosts[myIdx].clapCount + (wasClapped ? 1 : -1)).clamp(0, 999999);
      }
      notifyListeners();
    }
  }

  Future<List<CommunityComment>> getComments(String entryId) async {
    return CloudflareService.instance.getCommunityComments(entryId);
  }

  Future<bool> addComment({
    required String entryId,
    required String body,
    bool isAnonymous = false,
    String? displayName,
  }) async {
    final ok = await CloudflareService.instance.addCommunityComment(
      entryId: entryId,
      body: body,
      isAnonymous: isAnonymous,
      displayName: displayName,
      profileImageUrl: _profileImageUrl,
    );
    if (ok) {
      final idx = _feed.indexWhere((e) => e.id == entryId);
      if (idx != -1) {
        _feed[idx].commentCount++;
        notifyListeners();
      }
    }
    return ok;
  }

  Future<bool> deleteComment({required String commentId, required String entryId}) async {
    final ok = await CloudflareService.instance.deleteComment(commentId);
    if (ok) {
      final idx = _feed.indexWhere((e) => e.id == entryId);
      if (idx != -1) {
        _feed[idx].commentCount = (_feed[idx].commentCount - 1).clamp(0, 999999);
        notifyListeners();
      }
    }
    return ok;
  }

  Future<void> deletePost(String entryId) async {
    try {
      if (!await CloudflareService.instance.withdrawPublication(entryId)) {
        return;
      }
      await EntryDao.instance.setPublishedRevision(entryId, null);
      _myPosts.removeWhere((e) => e.id == entryId);
      _feed.removeWhere((e) => e.id == entryId);
      notifyListeners();
    } catch (e) {
      debugPrint('[CommunityState] deletePost: $e');
    }
  }

  void refresh() => loadFeed(refresh: true);

  // ── Write Backs / Reflections ──────────────────────────────────────────────

  List<Map<String, dynamic>> _myWriteBacks = [];
  List<Map<String, dynamic>> _receivedWriteBacks = [];
  bool _writeBacksLoading = false;

  List<Map<String, dynamic>> get myWriteBacks => _myWriteBacks;
  List<Map<String, dynamic>> get receivedWriteBacks => _receivedWriteBacks;
  bool get writeBacksLoading => _writeBacksLoading;

  Future<void> loadMyWriteBacks() async {
    _writeBacksLoading = true;
    notifyListeners();
    _myWriteBacks = await CloudflareService.instance.getMyWriteBacks();
    _writeBacksLoading = false;
    notifyListeners();
  }

  Future<void> loadReceivedWriteBacks() async {
    _writeBacksLoading = true;
    notifyListeners();
    _receivedWriteBacks = await CloudflareService.instance.getReceivedWriteBacks();
    _writeBacksLoading = false;
    notifyListeners();
  }

  Future<bool> submitWriteBack(dynamic reflection) async {
    // reflection is a Reflection model — convert to map
    try {
      final map = reflection.toMap() as Map<String, dynamic>;
      final ok = await CloudflareService.instance.submitWriteBack(map);
      if (ok) {
        // Refresh my write backs list
        _myWriteBacks = await CloudflareService.instance.getMyWriteBacks();
        notifyListeners();
      }
      return ok;
    } catch (e) {
      debugPrint('[CommunityState] submitWriteBack: $e');
      return false;
    }
  }

  /// Submit from a raw map (created via EditorScreen with ReflectionHeaderBlock).
  Future<bool> submitWriteBackMap(Map<String, dynamic> map) async {
    try {
      final ok = await CloudflareService.instance.submitWriteBackMap(map);
      if (ok) {
        loadFeed(refresh: true);
        loadReceivedWriteBacks();
      }
      return ok;
    } catch (e) {
      debugPrint('[CommunityState] submitWriteBackMap: $e');
      return false;
    }
  }

  Future<bool> deleteWriteBack(String id) async {
    final ok = await CloudflareService.instance.deleteWriteBack(id);
    if (ok) {
      _myWriteBacks.removeWhere((r) => r['id'] == id);
      _receivedWriteBacks.removeWhere((r) => r['id'] == id);
      _feed.removeWhere((e) => e.id == id); // also drop from sanctuary feed cache
      notifyListeners();
    }
    return ok;
  }

  Future<bool> publishPrivateWriteBack(String id) async {
    final ok = await CloudflareService.instance.publishWriteBack(id);
    if (ok) {
      final idx = _myWriteBacks.indexWhere((r) => r['id'] == id);
      if (idx != -1) {
        _myWriteBacks[idx] = {..._myWriteBacks[idx], 'is_private': false};
        notifyListeners();
      }
      loadFeed(refresh: true);
    }
    return ok;
  }

  Future<void> toggleReflectionClap(String reflectionId, bool wasClapped) async {
    try {
      if (wasClapped) {
        await CloudflareService.instance.removereflectionClap(reflectionId);
      } else {
        await CloudflareService.instance.clapReflection(reflectionId);
      }
      _patchReflectionClapCount(reflectionId, wasClapped);
    } catch (e) {
      debugPrint('[CommunityState] toggleReflectionClap: $e');
    }
  }

  /// Patches the clap count for [reflectionId] across every list that may
  /// hold a copy of it (my write backs, received write backs, feed cache),
  /// so every screen shows the same number without needing a refetch.
  void _patchReflectionClapCount(String reflectionId, bool wasClapped) {
    void patch(List<Map<String, dynamic>> list) {
      final idx = list.indexWhere((r) => r['id'] == reflectionId);
      if (idx != -1) {
        final current = (list[idx]['clap_count'] as int? ?? 0);
        list[idx] = {
          ...list[idx],
          'clap_count': wasClapped ? (current - 1).clamp(0, 999999) : current + 1,
        };
      }
    }
    patch(_myWriteBacks);
    patch(_receivedWriteBacks);
    notifyListeners();
  }
}
