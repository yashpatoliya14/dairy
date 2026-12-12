# Speed baseline (before the Riverpod refactor)

`flutter test test_perf/perf_baseline_test.dart`, 500 customers, median ms in the test engine
(debug mode, no GPU). Compare only with later runs of the same test.

| Step | 1.1.41 (GetX, before refactor) |
|---|---|
| open app (dashboard) | 3475.3 |
| switch to Customers tab | 743.0 |
| type one letter in search (2 edits) | 371.4 |
| scroll customer list (1 fling) | 779.8 |
| switch to Messages tab | 587.8 |
| switch to Home tab | 391.6 |

## After the refactor (phase 5, speed work)

The test now also counts widget rebuilds per step. That count does not depend on how busy the
machine is, so trust it over the milliseconds (the same code has measured 1.5 s to 7 s for "open app").

| Step | Before phase 5: ms / rebuilds | After phase 5: ms / rebuilds |
|---|---|---|
| open app (dashboard) | 7378.8 / 4213 | 4411.0 / 1045 |
| switch to Customers tab | 1482.6 / 5340 | 463.4 / 876 |
| type one letter in search (2 edits) | 642.7 / 1944 | 724.4 / 1944 |
| scroll customer list (1 fling) | 1586.3 / 2942 | 1616.8 / 2942 |
| switch to Messages tab | 1487.6 / 6181 | 902.4 / 1824 |
| switch to Home tab | 911.5 / 6040 | 353.9 / 898 |

What changed:
- Tabs are built the first time they are opened, and switching tabs no longer rebuilds the other three.
- Search: the query is prepared once per letter, customers are sorted once per list (not per letter),
  and the Messages tab converts its rows once per server reply.
- Loader animations repaint on their own layer.
- Large server replies and saved copies (48 KB or more) are parsed off the UI thread (`core/utils/json.dart`).
  The test engine cannot show this; it matters on a phone with hundreds of customers.

## Lighter customer cards

A card went from 253 widgets to 192: its ⋮ menu, Details and Entry buttons are drawn on the card's own
Material (`_CardButton` in `customer_tile.dart`) instead of a full Material button each. It looks the same
(the before/after render is byte-identical) and keeps the 48 dp touch area.

| Step | Before: ms / rebuilds | After: ms / rebuilds |
|---|---|---|
| open app (dashboard) | 4411.0 / 1045 | 2149.8 / 1045 |
| switch to Customers tab | 463.4 / 876 | 283.8 / 888 |
| type one letter in search (2 edits) | 724.4 / 1944 | 276.3 / 1416 |
| scroll customer list (1 fling) | 1616.8 / 2942 | 615.3 / 2010 |
| switch to Messages tab | 902.4 / 1824 | 467.9 / 1824 |
| switch to Home tab | 353.9 / 898 | 172.1 / 916 |
