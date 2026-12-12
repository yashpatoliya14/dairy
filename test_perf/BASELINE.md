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
