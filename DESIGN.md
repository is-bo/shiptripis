# Wassla — visual world

Durable visual decisions for the Flutter V1 client. Implemented in
`mobile/lib/design/`. A screen that needs a colour, size, radius or duration
takes it from there; it never names a value.

## The world

**A calm ticket desk.**

Ivory ground, navy type, white cards with a hairline. A page says one thing,
shows the one next step, and stops. Somebody who has never used an app must be
able to send a parcel, late at night and tired, without reading twice.

What people worry about is *where is my parcel* and *what happens to my
money*. Those two get the big type. Everything else is quiet or on the next
page.

One picture carries the life of the app: **the dotted Earth**, rising from the
bottom of the page. It appears where the app opens, while a parcel is in the
air, when it has arrived, and as a small edge in the Home card of a trip that
is under way. It is one widget (`design/earth.dart`), so size, height, blue
and dots are the same everywhere. It never appears on a list, a form or a
card for something that is not moving, and there is no Earth on Home when
nothing is on its way.

The route page is the one place that looks at it from above:
`design/route_earth.dart` turns the same blue and the same dots to the real
cities and draws the way between them.

**Anti-references:** cartoon icons, coins, shields and suitcases; stamps and
boarding passes used as decoration; photographs of the planet; several
colours competing on one page.

## Ground and colour

Ivory page (`#F8F6F1`), white cards, navy (`#042D49`) for headings and main
buttons. Colour carries meaning, never decoration:

| Role | Means |
|---|---|
| navy | The main action of the page |
| yellow | The route already travelled, the selected tab and "Send a parcel". Nothing else |
| green | Done, safe, verified, money earned |
| terracotta | Late, or it needs you |
| amber | Waiting, nobody is blocked |
| rust | Failed, cancelled, disputed, destructive |
| blue | Links, and what is under way |

**Status is never colour alone.** Every status carries an icon and a word.

Dark is a first-class scheme, not an inversion: surfaces separate by
lightness, and the soft fills become deep tints of the same hue.

## Cards, icons and lines

- A fact that belongs with others is a row in one white card, not a card of
  its own. A row is an icon or picture, a title, one quiet line, and an arrow
  when it opens something.
- Icons are the app's own line set (`design/identity.dart`) and Material's
  rounded set. Sending is a parcel with speed lines.
- A parcel shows the sender's photo, or the icon of its kind on sand.
- A person without a photo shows a letter. A verified person has the green
  tick on the picture.
- A parcel's progress is four steps on one line, with its button under it.
- Handover codes are two rows of four large letters.

## Type

- **Fraunces** for screen titles and money, **DM Sans** for all other Latin
  text.
- **El Messiri** for Arabic titles, **Noto Sans Arabic** for Arabic text.

All fonts are **bundled as assets**, not fetched at runtime. A sender standing
in a stairwell in Bab Ezzouar on a bad connection should not see a font swap.

Money uses **tabular figures** so amounts align down a column, and money is
never set in a face that renders `€37.50` narrower than `€137.50`.

Sizes map to Material's type-scale roles and scale with the OS font-size
setting. No screen hard-codes a point size and no layout breaks at 200%.

## Structure

- **Bottom navigation bar, docked, four destinations**: Home, My parcels,
  My trips, Messages. Profile is the picture at the top of Home. Labelled, because icon-only navigation is ambiguous in French
  and Arabic. Notifications live in the header bell, never as a tab.
- The bar is a solid surface with a hairline top edge. It is **not** a floating
  pill over `extendBody: true` — that construction is the direct cause of the
  overlap bug this rebuild exists to fix.
- One shared inset contract (`NavigationInsetScope` → `AppScaffold`) means no
  screen ever hard-codes bottom padding.
- Each tab owns its own navigator, so back behaviour is per-tab and the system
  Back gesture always works.

## Motion

Short and functional: 160 ms for state, 260 ms for entrance. The one expressive
movement is the plane travelling once, over 1.2 s, to where the trip stands.
**Nothing moves on a page at rest**, so a page that is only being read costs no
battery. The Earth is drawn once and kept in its own layer; only the thin line
above it is drawn again while the plane moves. Everything honours the
platform's Reduce Motion setting.

## Money and lifecycle: the two things that must be unmistakable

**Money.** Every amount the user sees is a server value rendered verbatim. The
Dart `Money` type deliberately has no `+` or `-` operator, so a screen
physically cannot compute an authoritative total. Each side sees one figure of
its own: the sender what they pay (and what comes back to them), the traveler
what they are paid. Neither sees the other's, nor Wassla's fee, and no wording
lets them work it out:

```
You pay              €37.50        (the sender)
You receive          €30.00        (the traveler)
```

An amount already paid is shown as a subtraction from the total, labelled as
already paid, never as an extra line item that looks like a second charge.

**Lifecycle.** A delivery is always shown as a position on its route: what has
happened, what is happening, what is next, and who is waiting on whom. The
user should never have to infer their own next action from a status word.

## Craft floor

Every surface ships its loading, empty, error and offline states. Every
interactive target is at least 48 dp with 8 dp between neighbours. Every icon
that carries meaning has a semantic label. Nothing sits under the navigation
bar, the keyboard, the home indicator, or a display cutout — in either text
direction, at any font scale, on any of the tested device sizes.
