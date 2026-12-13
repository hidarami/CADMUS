import 'dart:math' as math;

import '../config/labels.dart';
import 'published_entry.dart';

// ─────────────────────────────────────────────────────────────────────────────
// FEATURED RANKING (client side)
//
// Picks the piece that sits in the Read panel hero. The server computes the
// same ranking for everyone (see cloudflare/src/index.js: rankFeatured) and
// the client falls back to this when offline or when the server is down.
//
// Eligibility: at least 150 words, published in the last 14 days.
// Score: (appreciations*2 + comments*3 + uniqueViews*0.25) / (ageHours+6)^1.3
// The decay is smooth, so newer work can compete with older work that has
// gathered more appreciation. One piece per author in the ranked list.
// Fallback: if nothing is eligible (or nothing has any engagement), the
// newest eligible piece wins — and if there is no eligible piece at all,
// the newest piece overall — so the hero is never empty while the feed
// has anything in it.
// ─────────────────────────────────────────────────────────────────────────────

class FeaturedPick {
  const FeaturedPick({
    required this.entry,
    required this.reason,
    required this.score,
  });

  final PublishedEntry entry;

  /// Why this piece is featured, shown as the hero label.
  final String reason;

  final double score;
}

int featuredWordCount(String content) {
  if (content.trim().isEmpty) return 0;
  return content.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
}

bool featuredEligible(PublishedEntry e, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final age = n.difference(e.createdAt);
  if (age.isNegative || age.inDays > 14) return false;
  return featuredWordCount(e.content) >= 150;
}

double featuredScore(PublishedEntry e, {DateTime? now, int views = 0}) {
  final n = now ?? DateTime.now();
  var ageHours = n.difference(e.createdAt).inHours.toDouble();
  if (ageHours < 0) ageHours = 0;
  final engagement = e.clapCount * 2 + e.commentCount * 3 + views * 0.25;
  return engagement / math.pow(ageHours + 6, 1.3);
}

int _byScoreThenRecency(FeaturedPick a, FeaturedPick b) {
  final byScore = b.score.compareTo(a.score);
  if (byScore != 0) return byScore;
  final byDate = b.entry.createdAt.compareTo(a.entry.createdAt);
  if (byDate != 0) return byDate;
  return a.entry.id.compareTo(b.entry.id);
}

/// The ranked featured list: eligible pieces by score, one per author.
/// Deterministic for every viewer given the same input.
List<FeaturedPick> rankFeatured(List<PublishedEntry> entries, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final eligible = entries.where((e) => featuredEligible(e, now: n)).toList();
  final picks = eligible
      .map((e) => FeaturedPick(
            entry: e,
            reason: _reasonFor(e),
            score: featuredScore(e, now: n),
          ))
      .toList()
    ..sort(_byScoreThenRecency);

  final seenAuthors = <String>{};
  final out = <FeaturedPick>[];
  for (final p in picks) {
    if (seenAuthors.add(p.entry.userId)) out.add(p);
  }
  return out;
}

String _reasonFor(PublishedEntry e) {
  final engaged = e.clapCount > 0 || e.commentCount > 0;
  return engaged ? Labels.featuredMostAppreciated : Labels.featuredNew;
}

/// The hero pick. Never null while [entries] is non-empty.
FeaturedPick? pickFeatured(List<PublishedEntry> entries, {DateTime? now}) {
  if (entries.isEmpty) return null;
  final n = now ?? DateTime.now();
  final ranked = rankFeatured(entries, now: n);
  if (ranked.isNotEmpty) {
    final top = ranked.first;
    final engaged =
        top.entry.clapCount > 0 || top.entry.commentCount > 0;
    if (engaged) return top;
    // Nothing has engagement yet: feature the newest eligible piece.
    final newest = _newest(ranked.map((p) => p.entry).toList());
    return FeaturedPick(
        entry: newest, reason: Labels.featuredNew, score: top.score);
  }
  // Nothing eligible: newest piece overall, so the hero still has content.
  return FeaturedPick(
      entry: _newest(entries), reason: Labels.featuredNew, score: 0);
}

PublishedEntry _newest(List<PublishedEntry> entries) {
  var best = entries.first;
  for (final e in entries.skip(1)) {
    final byDate = e.createdAt.compareTo(best.createdAt);
    if (byDate > 0 || (byDate == 0 && e.id.compareTo(best.id) < 0)) {
      best = e;
    }
  }
  return best;
}
