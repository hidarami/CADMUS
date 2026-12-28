# Cadmus design system

The rules every screen is checked against. If a new screen breaks one of
them, change the screen.

## The idea

Cadmus is a place to write anything. It is private first, with an optional
community. The interface is quiet: type, space and one accent do the
decorating. Nothing glows, nothing is tinted, nothing is translucent unless
it floats over content.

**The one-second test:** tap **+** and you are typing. No collection to
pick, no form to choose, no title to give.

## Product rules

1. **Write first.** Anything that needs a decision before typing is wrong.
2. **The text decides the form.** Poems keep their line breaks, essays get
   room. The writer is never asked what kind of writing it is.
3. **Optional means out of the way.** Title, cover image, collection and
   publishing never block saving. Publish opens a review of the current piece.
4. **Private by default, public by invitation.** The Read tab appears only
   when the writer asks for it (Menu → Read and share, or Settings).
5. **No pressure.** No streaks, goals, timers or nags. Nothing reads the
   writer's words for mood.
6. **Never lose words.** Auto-save always, with a quiet "Saved".

## Visual rules

1. **One hero per screen.** One thing is large; the rest is quiet. Squint at
   the screen for five seconds: the most important thing should be obvious.
2. **Type does the decorating.** Crimson Pro for titles and reading, Inter
   for interface text. Large type, big dates, ghost numerals.
3. **Space and hairlines, not boxes.** A 1 px rule at 8-12% opacity beats a
   card with a shadow.
4. **Two colours only: pure black and pure white.** Light mode is mostly
   white with black type; dark mode is mostly black with white type. The
   accent is the ink colour itself (`AppColors.accent == AppColors.ink`).
   Greys are those two colours at reduced strength.
5. **Glass only for controls floating over content**, such as the editor's
   formatting pills and the round buttons at the top of Home. Glass never
   holds explanatory text, menus or cards.
6. **Solid surfaces.** Panels (the menu, sheets, dialogs) are opaque.
7. **At most two visible controls** on a screen besides the content and the
   one primary action. The rest goes behind a single overflow.
8. **One scale.** Radius 4 / 12 / 16 / 24 / full. Spacing in steps of 4.
   About five text sizes. No shadows except on floating controls.
9. **Accessible.** Body text meets 4.5:1 contrast (`mutedLight` `#595959`
   is 7:1 on white, `mutedDark` `#A6A6A6` is 8:1 on black). Touch targets are
   at least 44 px. Respect system font scaling and reduced motion.

## Reading and sharing

- Use one S-curve on Read. Keep the author and action above the final 48 logical pixels. Let the header grow with the text.
- On You, center the portrait on the crest of a symmetrical arch. Keep identity and statistics on the page background in both modes.
- Use a sliding underline for sections and one menu for topics. Preserve room for the writing.
- Shared artwork contains no web addresses. Put published links in the share text and Copy link action.

## Navigation rules

- Default tabs: **Write · Shelf · You**, with a centre **+**. A **Read** tab
  joins them once the community is switched on.
- Gestures are shortcuts, never the only way: swipe right goes back, and a
  back arrow is always present.
- Every empty state shows one visible action or invitation.

## Motion rules

- Keep the clock glyph animation inside its own repaint boundary. Stop its continuous motion when the system requests reduced motion.
- Reading progress updates should redraw the indicator without rebuilding the document.
- Springs are critically damped (damping ratio 1): **no bounce, no overshoot**.
  Use `lib/theme/motion.dart`: `Motion.glide`, `SpringCurve`, `springTo`.
- Controls yield a little under a finger and return smoothly: use `Pressable`.
- Soft corners are continuous (squircle, `RoundedSuperellipseBorder`) via
  `Squircle` and `Surface`. Edge-to-edge surfaces stay straight. Do not round
  everything.
- Shadows are wide and faint (`SoftShadow.of()`), never a hard drop shadow.
- Big moments use the **liquid reveal** (`LiquidRoute`): a blob of ink grows
  from what was touched, with a surface-tension wobble that settles. Only for
  important navigation (the menu, a new piece), not every touch.
- The bottom bar (`LiquidNavBar`) has a scoop in its top edge and a circle that
  glides between tabs, stretching a little with speed.
- The C draws itself from the upper terminal to the split pen nib. The letters settle in sequence. Tap to skip. Reduced motion shows the finished mark.
- Read uses a moving wave as the header scrolls away. Covers move more slowly than the page. Both effects stop with reduced motion.
- No live blur or shaders on scrolling lists. Wrap animated areas in
  `RepaintBoundary`. Hold 60 fps on a mid-range Android phone.

## Words

One term per idea, defined in `lib/config/labels.dart`:

| Word | Means |
| --- | --- |
| piece | one thing you wrote (poem, diary day, essay, chapter) |
| collection | an optional group of pieces |
| Shelf | where your collections live |
| Read | the optional community tab |
| Replies | pieces written back to someone else's piece |

Plain words over poetic ones. Say what a thing does.

## Colour

| Token | Light | Dark |
| --- | --- | --- |
| Page (`AppColors.paper`) | `#FFFFFF` | `#000000` |
| Text and controls (`AppColors.ink`) | `#000000` | `#FFFFFF` |
| Muted | `#595959` | `#A6A6A6` |
| Accent | same as ink | same as ink |

`AppColors.ink`, `paper` and `accent` follow the current mode through
`AppColors.dark`, which `AppState` sets whenever light/dark changes. They are
getters, so they cannot be used in `const` expressions.

The sun/moon glyph on Home changes with the clock (dawn, day, dusk, night)
and uses no location.
