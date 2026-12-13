# Product

## Who it is for

Anyone who writes, in any form, and wants one beautiful place to do it
without setting anything up first. Some people will only ever write
privately. Some will want readers.

## Core experience

1. Tap **+**. The editor opens with the cursor ready.
2. Write. A title is optional (the first line stands in for one in lists).
   Text auto-saves, and a quiet word count and "Saved" show at the top.
3. Read it back. The reader is type-led, with the layout following the
   writing.
4. Optionally, put the piece in a **collection**, add a cover image, share it
   as a card, export it, or publish it.

## Features

- **Pieces and collections.** A piece does not need a collection. Collections
  group pieces (a book, a notebook, a series) and are created from the Shelf.
- **Editor.** Bold and italic are always visible, along with images; a "more"
  button opens headings, lists, alignment, links and embeds. Version history
  and a Bin for deleted pieces.
- **Privacy.** App lock (PIN, biometrics, recovery code), local search,
  PDF/TXT export, full JSON backup and restore.
- **Share cards.** Editorial, Magazine and Quote Story formats.
- **Community (optional).** Appears as a **Read** tab after you choose
  Menu → Read and share. Publish named or anonymous pieces, appreciate,
  comment, and write back. Sign-in is required only for this.
- **Notifications.** Asked for only after your first publish, for
  appreciations and replies.
- **Time of day.** A small sun or moon on Home follows the clock.

## What gets featured

The **Read** tab hero is decided by the server (`GET /featured/ranked` in
`cloudflare/src/index.js`), the same for every viewer. A cron job
recomputes the pick every 6 hours and stores it (`featured_current` +
`featured_history`); requests in between serve that pick (or rank live if
none is fresh). The app carries the same ranking as an offline fallback
(`lib/models/featured_ranking.dart`). The rules:

- **Eligible:** published, not hidden by its author, not reported by
  3+ distinct people (once moderation exists), at least ~150 words, and
  published in the last 14 days. Anonymous pieces are eligible and shown
  as Anonymous.
- **Score:** `(appreciations*2 + comments*3 + unique views*0.25) /
  (age in hours + 6)^1.3`. The decay is smooth, so newer work can compete
  with older work that has gathered more appreciation.
- **One piece per author** in the featured list. An author who was the
  scheduled hero (or pinned) in the last 3 days is skipped for the next
  hero, so the same voice does not sit on top for days.
- **Fallback:** if nothing has engagement, the newest eligible piece is
  featured; if nothing is eligible at all, the newest published piece —
  the hero is never empty while anything is published.
- **Editorial pin:** an editor can pin a piece over the hero for a set
  duration (`POST /featured`, restricted to the `ADMIN_USER_IDS` env var).
  The hero label says "editor's pick".
- The hero label says why: most appreciated lately, newly shared, or
  editor's pick.

## Removed on purpose

Tasks, 21 themes and live weather atmospheres, Minimalist Mode, the tutorial
overlay and onboarding slides, word-milestone celebrations, the sentiment
tint, per-piece time tracking, and the location permission.

## Not built yet

- Server-side push for notifications (the on-device half exists).
- Replies written as ordinary pieces linked to the piece they answer.
- Coins: deferred until there is a community that needs them.
