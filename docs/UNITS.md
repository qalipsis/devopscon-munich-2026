# The units, block by block

One objective · one change · one run · one observation.

Every unit starts from a tag: `git checkout unit-1.1`. The finished state of a unit is the next tag,
so a unit that fails on your laptop never blocks the next one. `git checkout main` returns to the end state.

## Block 1 — Setup and first run

| # | Tag | What you do |
|---|---|---|
| 1.1 | `unit-1.1` | `./up.sh`, then open the Chaos Mixer (the token is printed) |
| 1.2 | `unit-1.2` | Open http://localhost:8400, start the campaign `http-only`, watch the live report |
| 1.3 | `unit-1.3` | Start it again with an impossible `workshop.http.p99`. Red verdict, failing step named |

The verdict of a campaign is the only thing blocks 2 to 5 reuse. Everything after this is that same
verdict, one step closer to a pipeline.

## Block 2 — The blind spot

| # | Tag | What you do |
|---|---|---|
| 2.1 | `unit-2.1` | `./run.sh http-only` — the verdict is now an exit code: `echo $?` |
| 2.2 | `unit-2.2` | Chaos Mixer: `persister.pool-starvation` to 9/10. `./run.sh http-only` again. Still green |
| 2.3 | `unit-2.3` | `./run.sh end-to-end` — red. The orders wait in Kafka; the lag and the end-to-end p99 grow |
| 2.4 | `unit-2.4` | Write lines 1, 2 and 3 of the gate checklist |

## Block 3 — Correctness is part of the gate

| # | Tag | What you do |
|---|---|---|
| 3.1 | `unit-3.1` | Chaos Mixer: `persister.corruption-rate` to 5. `./run.sh end-to-end` stays green, `./run.sh db-verification` is red. Fast *and* wrong is still a failure |
| 3.2 | `unit-3.2` | `./run.sh end-to-end,dlq-watch workshop.duration=30s workshop.timeout=90s`: both scenarios in one campaign, with `persister.failure-rate` at 100 |
| 3.3 | `unit-3.3` | `./run.sh ramp` — find the rate at which the lag stops coming back down |

## Block 4 — Your own system

No software. The worksheet `worksheets/architecture.md`, then one gate sentence.

## Block 5 — The CI performance gate

| # | Tag | What you do |
|---|---|---|
| 5.1 | `unit-5.1` | Copy your checklist into `gate.env`, then `./gate.sh` under *All clear* and under `Pool exhaustion` |
| 5.2 | `unit-5.2` | `./gate-ci.sh` — act runs `.github/workflows/performance-gate.yml` on your laptop |
| 5.3 | `unit-5.3` | Shorten the run: assert on the steady state, leave out the warm-up seconds |

The workflow file is the deliverable. The runner is a detail: the same file runs in your own CI.
