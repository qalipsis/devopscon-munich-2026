# The gate checklist

One line per number you measure. At minute 90 this page *is* the configuration of your pipeline job:
block 5 only copies it into `gate.env`.

Name: ______________________________    Laptop: ____________________

| # | Signal | Measured | Threshold chosen | Asserted by | Key in `gate.env` |
|---|---|---|---|---|---|
| 1 | HTTP p99 of `POST /orders` | | | `http-only` | `workshop.http.p99` |
| 2 | End-to-end p99 (POST → persisted) | | | `end-to-end` | `workshop.e2e.p99` |
| 3 | Consumer lag of group `persister` | | | `end-to-end`, `db-verification`, `batch` | `workshop.kafka.max-lag` |
| 4 | Rows missing or wrong in PostgreSQL | | | `db-verification` | — (always 0) |
| 5 | Orders in the dead-letter topic | | | `end-to-end` | — (counts only) |
| 6 | Rate at the knee (ramp) | | | `ramp` | `workshop.rate` stays below it |

**Rules of this page**

1. A threshold comes from a measurement on *this* laptop, never from a round number on a slide.
2. Write the measurement before the threshold. The threshold is the measurement plus the margin you
   are willing to defend in a review.
3. A signal with no line here cannot fail a build on Monday.

**The one that matters**

Which line stays green while the system is already broken? ______________________________

Why? ______________________________________________________________________________
