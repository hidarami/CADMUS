import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/env.dart';
import '../models/community_comment.dart';
import '../models/entry.dart';
import '../models/published_entry.dart';
import '../models/story.dart';
import 'backend_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// CLOUDFLARE SERVICE
// Talks to the Cadmus Worker API (Cloudflare Workers + D1 + R2 — see
// `cloudflare/` and CLOUDFLARE_SETUP.md). All operations fail soft so local
// SQLite always wins — internet is optional, never a blocker.
//
// Auth: email/password (PBKDF2 hashes server-side) or Google ID token,
// exchanged for a 30-day HS256 JWT stored in SharedPreferences.
// Setup:
//   1. Deploy the Worker (CLOUDFLARE_SETUP.md) — one `wrangler deploy`.
//   2. Pass its URL at build time: --dart-define=CLOUDFLARE_API_URL=https://…
// ─────────────────────────────────────────────────────────────────────────────

class CloudflareService implements BackendService {
  CloudflareService._();
  static final CloudflareService instance = CloudflareService._();

  static String get _apiUrl => Env.cloudflareApiUrl;
  static String get _googleWebClientId => Env.googleWebClientId;

  static const _kToken = 'cadmus_token';
  static const _kUserId = 'cadmus_user_id';
  static const _kUserEmail = 'cadmus_user_email';

  String? _token;
  String? _userId;
  String? _userEmail;

  static Future<void> initialize() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      instance._token = prefs.getString(_kToken);
      instance._userId = prefs.getString(_kUserId);
      instance._userEmail = prefs.getString(_kUserEmail);
      if (!_isConfiguredUrl(_apiUrl)) {
        debugPrint('[Cloudflare] no CLOUDFLARE_API_URL — offline mode');
      }
    } catch (e) {
      debugPrint('[Cloudflare] init failed: $e');
    }
  }

  static bool _isConfiguredUrl(String url) => url.isNotEmpty;

  String get _base => _apiUrl.endsWith('/')
      ? _apiUrl.substring(0, _apiUrl.length - 1)
      : _apiUrl;

  @override
  bool get isConfigured => _isConfiguredUrl(_apiUrl);

  @override
  bool get isAuthenticated => _token != null && _userId != null;

  @override
  String? get userId => _userId;

  @override
  String? get userEmail => _userEmail;

  // ── HTTP helpers ────────────────────────────────────────────────────────────

  Map<String, String> _headers({bool auth = true}) => {
        'Content-Type': 'application/json',
        // Descriptive UA: helps the Worker distinguish API clients behind
        // Cloudflare bot filtering on workers.dev subdomains.
        'User-Agent': 'Cadmus/2.0.1',
        if (auth && _token != null) 'Authorization': 'Bearer $_token',
      };

  /// Sends [method] to [path]; returns decoded JSON on 2xx, null otherwise.
  /// Never throws — callers treat null as "offline / failed".
  Future<dynamic> _send(String method, String path,
      {Object? body, bool auth = true}) async {
    if (!isConfigured) return null;
    try {
      final uri = Uri.parse('$_base$path');
      final headers = _headers(auth: auth);
      late http.Response res;
      switch (method) {
        case 'GET':
          res = await http.get(uri, headers: headers).timeout(_timeout);
        case 'POST':
          res = await http
              .post(uri, headers: headers, body: jsonEncode(body))
              .timeout(_timeout);
        case 'PUT':
          res = await http
              .put(uri, headers: headers, body: jsonEncode(body))
              .timeout(_timeout);
        case 'PATCH':
          res = await http
              .patch(uri, headers: headers, body: jsonEncode(body))
              .timeout(_timeout);
        case 'DELETE':
          res = await http.delete(uri, headers: headers).timeout(_timeout);
      }
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return res.body.isEmpty ? null : jsonDecode(res.body);
      }
      debugPrint(
          '[Cloudflare] $method $path -> ${res.statusCode}: ${res.body}');
      return null;
    } on TimeoutException {
      debugPrint('[Cloudflare] $method $path timed out');
      return null;
    } catch (e) {
      debugPrint('[Cloudflare] $method $path failed: $e');
      return null;
    }
  }

  static const _timeout = Duration(seconds: 15);

  /// Like [_send] but returns the raw response so auth flows can surface the
  /// server's error message to the user.
  Future<http.Response?> _sendRaw(
      String method, String path, Object? body) async {
    if (!isConfigured) return null;
    try {
      final uri = Uri.parse('$_base$path');
      final headers = _headers(auth: false);
      late http.Response res;
      switch (method) {
        case 'POST':
          res = await http
              .post(uri, headers: headers, body: jsonEncode(body))
              .timeout(_timeout);
        default:
          res = await http.get(uri, headers: headers).timeout(_timeout);
      }
      return res;
    } catch (e) {
      debugPrint('[Cloudflare] $method $path failed: $e');
      return null;
    }
  }

  Future<void> _storeSession(Map<String, dynamic> data) async {
    final user = data['user'] as Map<String, dynamic>?;
    _token = data['token'] as String?;
    _userId = user?['id'] as String?;
    _userEmail = user?['email'] as String?;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_token != null) await prefs.setString(_kToken, _token!);
      if (_userId != null) await prefs.setString(_kUserId, _userId!);
      if (_userEmail != null) await prefs.setString(_kUserEmail, _userEmail!);
    } catch (e) {
      debugPrint('[Cloudflare] persist session failed: $e');
    }
  }

  Future<String?> _authError(http.Response? res) async {
    if (res == null) {
      return 'Could not reach the server. Check your connection.';
    }
    if (res.statusCode >= 200 && res.statusCode < 300) {
      try {
        await _storeSession(jsonDecode(res.body) as Map<String, dynamic>);
      } catch (e) {
        return 'Unexpected server response.';
      }
      return null;
    }
    try {
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return body['error']?.toString() ?? 'Sign-in failed (${res.statusCode}).';
    } catch (_) {
      return 'Sign-in failed (${res.statusCode}).';
    }
  }

  List<Map<String, dynamic>> _asMapList(dynamic decoded) {
    if (decoded is! List) return [];
    return decoded
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  // ── Auth ──────────────────────────────────────────────────────────────────

  @override
  Future<String?> signInWithEmail(String email, String password) async {
    final res = await _sendRaw(
        'POST', '/auth/signin', {'email': email.trim(), 'password': password});
    return _authError(res);
  }

  @override
  Future<String?> signUpWithEmail(String email, String password) async {
    final res = await _sendRaw(
        'POST', '/auth/signup', {'email': email.trim(), 'password': password});
    return _authError(res);
  }

  /// Sign in with Google — native account chooser (google_sign_in), then the
  /// ID token is verified by the Worker against Google's JWKS.
  @override
  Future<String?> signInWithGoogle() async {
    try {
      final clientId = _googleWebClientId.trim();
      if (clientId.isEmpty) {
        return 'Google sign-in needs the web client ID in this build. You can still use email.';
      }
      final googleSignIn = GoogleSignIn(serverClientId: clientId);
      final googleUser = await googleSignIn.signIn();
      if (googleUser == null) return 'Sign-in cancelled.';

      final googleAuth = await googleUser.authentication;
      final idToken = googleAuth.idToken;
      if (idToken == null) {
        return 'No ID token received from Google. Check GOOGLE_WEB_CLIENT_ID setup.';
      }
      final res = await _sendRaw('POST', '/auth/google', {'idToken': idToken});
      return await _authError(res);
    } on PlatformException catch (e) {
      if (e.code == 'sign_in_failed' &&
          RegExp(r'\b12500\s*:').hasMatch(e.message ?? '')) {
        return 'Google could not sign you in (error 12500). '
            'Try another Google account or sign in with email.';
      }
      // Google Play Services error code 10 = DEVELOPER_ERROR: the Android
      // OAuth client in Google Cloud Console is missing or has the wrong
      // SHA-1 fingerprint for this build's signing certificate.
      if (RegExp(r'\b10\b').hasMatch(e.message ?? '') ||
          e.message?.contains('DEVELOPER_ERROR') == true) {
        return 'Google did not recognize this Android app (error 10). '
            'Check the package and signing certificate in Google Auth Platform.';
      }
      if (e.code == 'network_error') {
        return 'Google sign-in could not connect. Check your internet and try again.';
      }
      return 'Google sign-in failed. Try again or sign in with email.';
    } catch (_) {
      return 'Google sign-in failed. Try again or sign in with email.';
    }
  }

  Future<String?> _socialUnavailable(String name) async =>
      '$name sign-in is not available yet. Use email or Google instead.';

  @override
  Future<String?> signInWithApple() => _socialUnavailable('Apple');
  @override
  Future<String?> signInWithFacebook() => _socialUnavailable('Facebook');
  @override
  Future<String?> signInWithGitHub() => _socialUnavailable('GitHub');
  @override
  Future<String?> signInWithDiscord() => _socialUnavailable('Discord');
  @override
  Future<String?> signInWithTwitter() => _socialUnavailable('Twitter/X');

  @override
  Future<void> signOut() async {
    _token = null;
    _userId = null;
    _userEmail = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kToken);
      await prefs.remove(_kUserId);
      await prefs.remove(_kUserEmail);
    } catch (e) {
      debugPrint('[Cloudflare] clear session failed: $e');
    }
    try {
      await GoogleSignIn().signOut();
    } catch (e) {
      debugPrint('[Cloudflare] google sign-out failed: $e');
    }
  }

  // ── Local content mirror ──────────────────────────────────────────────────

  @override
  Future<void> upsertStory(Story story) async {
    if (!isAuthenticated) return;
    await _send('PUT', '/stories', body: {...story.toMap(), 'user_id': userId});
  }

  @override
  Future<void> deleteStory(String id) async {
    if (!isAuthenticated) return;
    await _send('DELETE', '/stories/$id');
  }

  @override
  Future<List<Map<String, dynamic>>> fetchStories() async {
    if (!isAuthenticated) return [];
    return _asMapList(await _send('GET', '/stories'));
  }

  @override
  Future<void> upsertEntry(Entry entry) async {
    if (!isAuthenticated) return;
    final map = entry.toMap();
    if (entry.blocksJson != null) map['blocks_json'] = entry.blocksJson;
    map.remove('blocksJson');
    await _send('PUT', '/entries', body: {...map, 'user_id': userId});
  }

  @override
  Future<List<Map<String, dynamic>>> fetchEntries(String storyId) async {
    if (!isAuthenticated) return [];
    final rows = _asMapList(await _send('GET', '/entries?storyId=$storyId'));
    for (final row in rows) {
      row['blocksJson'] ??= row['blocks_json'];
    }
    return rows;
  }

  // ── Sanctuary: published entries ──────────────────────────────────────────

  @override
  Future<void> publishEntry({
    required Entry entry,
    bool isAnonymous = false,
    String? displayName,
    String? category,
    String? profileImageUrl,
  }) async {
    if (!isAuthenticated) throw Exception('Not authenticated');
    final response = await _send(
      'POST',
      '/published',
      body: {
        'id': entry.id,
        'user_id': userId,
      'title': entry.title,
        'content': entry.content,
        'blocks_json': entry.blocksJson,
        'is_anonymous': isAnonymous,
        'display_name': isAnonymous ? null : displayName,
        'header_image': entry.headerImage,
        'header_image_ratio': entry.headerImageRatio,
        'category': category,
        'literary_form': entry.document.form.name,
      'entry_date': entry.document.entryDate?.toIso8601String(),
        'profile_image_url': isAnonymous ? null : profileImageUrl,
      },
    );
    if (response is! Map || response['ok'] != true) {
      throw StateError('Could not publish this revision.');
    }
  }

  @override
  Future<List<PublishedEntry>> getPublishedEntries({
    int page = 0,
    int limit = 20,
  }) async {
    final rows = _asMapList(
        await _send('GET', '/published?page=$page&limit=$limit', auth: false));
    return rows.map(PublishedEntry.fromMap).toList();
  }

  @override
  Future<List<PublishedEntry>> getMyPublishedEntries() async {
    if (!isAuthenticated) return [];
    final rows = _asMapList(await _send('GET', '/published/mine'));
    return rows.map(PublishedEntry.fromMap).toList();
  }

  @override
  Future<PublishedEntry?> getPublishedEntry(String entryId) async {
    final data = await _send('GET', '/published/$entryId', auth: false);
    if (data is! Map) return null;
    final pub = PublishedEntry.fromMap(Map<String, dynamic>.from(data));
    pub.isOwner = pub.userId == userId;
    if (isAuthenticated) {
      final clapped = await getClappedEntryIds([entryId]);
      pub.hasClapped = clapped.contains(entryId);
    }
    return pub;
  }

  @override
  Future<List<PublishedEntry>> getPublicEntriesByUser(String targetUserId,
      {int limit = 12}) async {
    final rows = _asMapList(await _send(
        'GET', '/published/user/$targetUserId?limit=$limit',
        auth: false));
    return rows.map(PublishedEntry.fromMap).toList();
  }

  @override
  Future<void> deletePublishedEntry(String entryId) async {
    if (!isAuthenticated) return;
    await _send('DELETE', '/published/$entryId');
  }

  Future<bool> withdrawPublication(
    String entryId, {
    bool isReply = false,
  }) async {
    if (!isAuthenticated) return false;
    final collection = isReply ? 'writebacks' : 'published';
    final response = await _send('DELETE', '/$collection/$entryId');
    return response is Map && response['ok'] == true;
  }

  @override
  Future<void> setSanctuaryVisibility(bool visible) async {
    if (!isAuthenticated) return;
    await _send('POST', '/published/visibility', body: {'visible': visible});
  }

  // ── Claps, comments, views, featured ──────────────────────────────────────

  @override
  Future<void> clapEntry(String entryId) async {
    if (!isAuthenticated) return;
    await _send('POST', '/published/$entryId/clap');
  }

  @override
  Future<void> removeClap(String entryId) async {
    if (!isAuthenticated) return;
    await _send('DELETE', '/published/$entryId/clap');
  }

  Future<Set<String>> _mineIds(String path, List<String> ids) async {
    if (!isAuthenticated || ids.isEmpty) return {};
    final data = await _send('GET', '$path?ids=${ids.join(',')}');
    if (data is! Map) return {};
    final list = (data['ids'] as List?) ?? const [];
    return list.map((e) => e.toString()).toSet();
  }

  @override
  Future<Set<String>> getClappedEntryIds(List<String> entryIds) =>
      _mineIds('/claps/mine', entryIds);

  @override
  Future<List<CommunityComment>> getCommunityComments(String entryId) async {
    final rows = _asMapList(
        await _send('GET', '/published/$entryId/comments', auth: false));
    return rows.map(CommunityComment.fromMap).toList();
  }

  @override
  Future<bool> addCommunityComment({
    required String entryId,
    required String body,
    bool isAnonymous = false,
    String? displayName,
    String? profileImageUrl,
  }) async {
    if (!isAuthenticated) return false;
    final res = await _send('POST', '/published/$entryId/comments', body: {
      'body': body,
      'is_anonymous': isAnonymous,
      'display_name': isAnonymous ? null : displayName,
      'profile_image_url': isAnonymous ? null : profileImageUrl,
    });
    return res != null;
  }

  @override
  Future<bool> deleteComment(String commentId) async {
    if (!isAuthenticated) return false;
    final res = await _send('DELETE', '/comments/$commentId');
    return res != null;
  }

  @override
  Future<void> recordView(String entryId) async {
    if (!isAuthenticated) return;
    await _send('POST', '/published/$entryId/view');
  }

  @override
  Future<int> getTotalUniqueViewsByUser(String publisherUserId) async {
    final data =
        await _send('GET', '/views/total?userId=$publisherUserId', auth: false);
    if (data is! Map) return 0;
    return (data['total'] as num?)?.toInt() ?? 0;
  }

  /// The public landing-page URL for a published piece
  /// (`https://<worker-domain>/p/<id>`). Empty when no backend is configured.
  String pieceUrl(String entryId) => isConfigured ? '$_base/p/$entryId' : '';

  // ── Moderation ──────────────────────────────────────────────────────────

  Future<bool> createReport({
    required String targetType,
    required String targetId,
    required String reason,
    String? details,
  }) async {
    if (!isAuthenticated) return false;
    final res = await _send('POST', '/reports', body: {
      'target_type': targetType,
      'target_id': targetId,
      'reason': reason,
      'details': details,
    });
    return res != null;
  }

  /// Ids this user has blocked, or null when the request failed (so callers
  /// can tell "no blocks" apart from "offline" and keep the local set).
  Future<List<String>?> getBlockedIds() async {
    final data = await _send('GET', '/blocks');
    if (data is! List) return null;
    return data
        .whereType<Map>()
        .map((m) => m['blocked_id']?.toString())
        .whereType<String>()
        .toList();
  }

  Future<bool> blockUser(String blockedId) async {
    if (!isAuthenticated) return false;
    final res = await _send('POST', '/blocks', body: {'blocked_id': blockedId});
    return res != null;
  }

  Future<bool> unblockUser(String blockedId) async {
    if (!isAuthenticated) return false;
    final res = await _send('DELETE', '/blocks/$blockedId');
    return res != null;
  }

  /// Server-side featured ranking: `{pinned, hero, items, reason}` where
  /// hero/items are published-entry rows. Null when offline/unavailable —
  /// callers fall back to the client ranking over the loaded feed.
  Future<Map<String, dynamic>?> getRankedFeatured() async {
    final data = await _send('GET', '/featured/ranked', auth: false);
    if (data is! Map) return null;
    return Map<String, dynamic>.from(data);
  }

  @override
  Future<Map<String, dynamic>?> getActiveFeatured() async {
    final data = await _send('GET', '/featured', auth: false);
    if (data is! Map) return null;
    return Map<String, dynamic>.from(data);
  }

  @override
  Future<void> setFeaturedEntry(String entryId, Duration duration) async {
    if (!isAuthenticated) return;
    await _send('POST', '/featured', body: {
      'entryId': entryId,
      'durationSeconds': duration.inSeconds,
    });
  }

  // ── Images (R2 via the Worker) ────────────────────────────────────────────

  Future<String?> _uploadBytes(String path, String localPath) async {
    if (!isConfigured || !isAuthenticated) return null;
    try {
      final bytes = await File(localPath).readAsBytes();
      final res = await http
          .post(Uri.parse('$_base$path'),
              headers: {
                'Authorization': 'Bearer $_token',
                'Content-Type': 'image/png',
                'User-Agent': 'Cadmus/2.0.1',
              },
              body: bytes)
          .timeout(const Duration(seconds: 30));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        debugPrint(
            '[Cloudflare] upload $path -> ${res.statusCode}: ${res.body}');
        return null;
      }
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      return data['url'] as String?;
    } catch (e) {
      debugPrint('[Cloudflare] upload $path failed: $e');
      return null;
    }
  }

  /// Uploads the user's profile photo to R2 and returns its public URL.
  @override
  Future<String?> uploadProfileImage(String localPath) async {
    final url = await _uploadBytes('/media/avatar', localPath);
    if (url == null) return null;
    // Cache-bust so the new photo shows immediately everywhere.
    return '$url?t=${DateTime.now().millisecondsSinceEpoch}';
  }

  /// Uploads a share card PNG to R2 and returns its public URL.
  @override
  Future<String?> uploadShareCard(String localPath, String entryId) =>
      _uploadBytes('/media/share-card?entryId=$entryId', localPath);

  /// Updates this user's avatar URL on every past row they own.
  @override
  Future<void> backfillProfileImageUrl(String url) async {
    if (!isAuthenticated) return;
    await _send('POST', '/profile/backfill', body: {'url': url});
  }

  // ── Write-backs / reflections ─────────────────────────────────────────────

  Future<bool> _submitWriteBack(
      String method, String path, Map<String, dynamic> map) async {
    if (!isAuthenticated) return false;
    final res = await _send(method, path, body: map);
    return res != null;
  }

  @override
  Future<bool> submitWriteBack(Map<String, dynamic> map) =>
      _submitWriteBack('POST', '/writebacks', map);

  @override
  Future<bool> submitWriteBackMap(Map<String, dynamic> map) =>
      _submitWriteBack('POST', '/writebacks', map);

  @override
  Future<bool> updateWriteBack(String id, Map<String, dynamic> updates) async {
    if (!isAuthenticated) return false;
    final res = await _send('PATCH', '/writebacks/$id', body: updates);
    return res != null;
  }

  @override
  Future<bool> deleteWriteBack(String id) async {
    if (!isAuthenticated) return false;
    final res = await _send('DELETE', '/writebacks/$id');
    return res != null;
  }

  @override
  Future<bool> publishWriteBack(String id) async {
    if (!isAuthenticated) return false;
    final res = await _send('POST', '/writebacks/$id/publish');
    return res != null;
  }

  @override
  Future<List<Map<String, dynamic>>> getReflectionsForEntry(
      String originEntryId) async {
    return _asMapList(await _send(
        'GET', '/writebacks?originEntryId=$originEntryId',
        auth: false));
  }

  @override
  Future<List<Map<String, dynamic>>> getMyWriteBacks() async {
    if (!isAuthenticated) return [];
    return _asMapList(await _send('GET', '/writebacks/mine'));
  }

  @override
  Future<List<Map<String, dynamic>>> getReceivedWriteBacks() async {
    if (!isAuthenticated) return [];
    return _asMapList(await _send('GET', '/writebacks/received'));
  }

  @override
  Future<Map<String, dynamic>?> getWriteBackById(String id) async {
    final data = await _send('GET', '/writebacks/$id', auth: false);
    if (data is! Map) return null;
    return Map<String, dynamic>.from(data);
  }

  @override
  Future<void> clapReflection(String reflectionId) async {
    if (!isAuthenticated) return;
    await _send('POST', '/reflections/$reflectionId/clap');
  }

  @override
  Future<void> removereflectionClap(String reflectionId) async {
    if (!isAuthenticated) return;
    await _send('DELETE', '/reflections/$reflectionId/clap');
  }

  @override
  Future<Set<String>> getClappedReflectionIds(List<String> ids) =>
      _mineIds('/reflection-claps/mine', ids);

  @override
  Future<List<CommunityComment>> getReflectionReplies(
      String reflectionId) async {
    final rows = _asMapList(
        await _send('GET', '/reflections/$reflectionId/replies', auth: false));
    return rows.map((m) {
      m['entry_id'] = m['reflection_id'] ?? '';
      m['body'] = m['body'] ?? '';
      return CommunityComment.fromMap(m);
    }).toList();
  }

  @override
  Future<bool> addReflectionReply({
    required String reflectionId,
    required String body,
    bool isAnonymous = false,
    String? displayName,
    String? profileImageUrl,
  }) async {
    if (!isAuthenticated) return false;
    final res =
        await _send('POST', '/reflections/$reflectionId/replies', body: {
      'body': body,
      'is_anonymous': isAnonymous,
      'display_name': isAnonymous ? null : displayName,
      'profile_image_url': isAnonymous ? null : profileImageUrl,
    });
    return res != null;
  }
}
