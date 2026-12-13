import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';

import '../screens/community/community_entry_viewer.dart';
import 'cloudflare_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// DEEP LINKS
// Handles https://<worker-domain>/p/<id> links (Android App Links): cold
// start (getInitialLink) and warm links (uriLinkStream) both fetch the piece
// and open it in the community viewer. Instantiated early in main() so the
// cold-start link is not lost; navigation goes through [navigatorKey], which
// main() attaches to MaterialApp.
// ─────────────────────────────────────────────────────────────────────────────

class DeepLinkService {
  DeepLinkService._();

  static final DeepLinkService instance = DeepLinkService._();

  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  StreamSubscription<Uri>? _subscription;
  String? _lastOpenedId;
  DateTime? _lastOpenedAt;

  Future<void> init() async {
    final links = AppLinks();
    try {
      final initial = await links.getInitialLink();
      if (initial != null) _handle(initial);
    } catch (_) {
      // No initial link (normal launch) — nothing to do.
    }
    _subscription = links.uriLinkStream.listen(
      _handle,
      onError: (_) {},
    );
  }

  void dispose() {
    _subscription?.cancel();
    _subscription = null;
  }

  /// The piece id in a `/p/<id>` link, or null for anything else.
  static String? pieceIdFromUri(Uri uri) {
    final segments = uri.pathSegments;
    if (segments.length >= 2 && segments[0] == 'p' && segments[1].isNotEmpty) {
      return segments[1];
    }
    return null;
  }

  void _handle(Uri uri) {
    final id = pieceIdFromUri(uri);
    if (id == null) return;
    // getInitialLink and the stream can both deliver the cold-start link.
    final now = DateTime.now();
    if (_lastOpenedId == id &&
        _lastOpenedAt != null &&
        now.difference(_lastOpenedAt!).inSeconds < 5) {
      return;
    }
    _lastOpenedId = id;
    _lastOpenedAt = now;
    unawaited(_open(id));
  }

  Future<void> _open(String id) async {
    // At cold start the navigator may not be mounted yet (splash first).
    NavigatorState? nav;
    for (var i = 0; i < 25; i++) {
      nav = navigatorKey.currentState;
      if (nav != null) break;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    if (nav == null) return;
    var entry = await CloudflareService.instance.getPublishedEntry(id);
    if (entry == null) return;
    nav.push(
      MaterialPageRoute(builder: (_) => CommunityEntryViewer(entry: entry)),
    );
  }
}
