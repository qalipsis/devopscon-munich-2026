# Workshop scenarios

QALIPSIS load tests for the workshop platform.
They send orders to `ingest-service` and check what happens behind it: Kafka, the persister and PostgreSQL.

This is a standalone Gradle build. It uses Gradle 8.14, the `io.qalipsis.bootstrap` Gradle plugin 0.1.6 and QALIPSIS 0.18.g.
Plugins: HTTP, Kafka, SQL (`db-verification`), InfluxDB, and TimescaleDB (meters and events of the QALIPSIS web interface).

## Requirements

- No Java is needed for the workshop: `./gate.sh` runs Gradle and the scenarios in a container of
  `eclipse-temurin:21-jdk`, which joins the Compose network of the sandbox. To run Gradle here yourself
  (`./gradlew`, your IDE, `GATE_RUNNER=local ./gate.sh`), any Java from 8 up starts it, including 22, 25 or
  newer: Gradle itself and the scenarios then run on JDK 21, downloaded when it is missing
  (`gradle/gradle-daemon-jvm.properties` and the Kotlin toolchain). The pre-flight already downloads both.
- Network access to the platform host, on these ports:

  | Port | Service | Used by |
  |---|---|---|
  | 8081 | ingest-service (HTTP) | all scenarios except `dlq-watch` |
  | 9094 | Kafka (external listener) | `end-to-end`, `db-verification`, `ramp`, `dlq-watch` |
  | 5432 | PostgreSQL | `db-verification` |
  | 8086 | InfluxDB 2 | meters and events of all scenarios, and the consumer lag read by `end-to-end`, `db-verification`, `batch` and `ramp` |

The first build downloads QALIPSIS from Maven Central. Run `./gradlew build` once before the workshop, when you have internet.

The scripts of the repository root (`./run.sh`, `./gate.sh`) call these tasks for you.

## Run a scenario

```shell
./gradlew build            # compile the scenarios
./gradlew runHttpOnly      # run one scenario against localhost
```

On Windows, use `gradlew.bat` instead of `./gradlew`.

| Task | Scenario | What it does | Gate (the campaign fails when...) |
|---|---|---|---|
| `runHttpOnly` | `http-only` | POST orders. Checks the HTTP status and latency. | status is not 202, or HTTP p99 >= `workshop.http.p99` |
| `runHttpMax` | `http-max` | POST orders back to back, as fast as the service answers, with `workshop.max.minions` minions. Measures the rate the platform sustains and the HTTP latency. | never: no gate |
| `runEndToEnd` | `end-to-end` | POST orders, then waits for each `orders.persisted` event. Measures the end-to-end latency and the consumer lag. | status is not 202, an order is not persisted within `workshop.e2e.timeout`, end-to-end p99 >= `workshop.e2e.p99`, or the consumer lag >= `workshop.kafka.max-lag` |
| `runDbVerification` | `db-verification` | Like `end-to-end`, then reads the row in PostgreSQL and compares it with the order. | the row is missing or has a wrong `customer_id` or `total`, or the consumer lag >= `workshop.kafka.max-lag` |
| `runDlqWatch` | `dlq-watch` | Reads `orders.dlq` and counts the failed orders by reason. | never: it only counts |
| `runBatch` | `batch` | POST batches of orders to `/orders/batch`. | status is not 202, HTTP p99 >= `workshop.http.p99`, or the consumer lag >= `workshop.kafka.max-lag` |
| `runRamp` | `ramp` | Like `end-to-end`, but the rate grows step by step. Measures the consumer lag, without a gate. Use it to find the knee. | an order is not persisted within `workshop.e2e.timeout` |

When the campaign fails, the task fails and the exit code is not 0. So you can use a scenario as a gate in CI.

`./run.sh` shows the live report of QALIPSIS when it runs in a terminal. The Gradle tasks switch it off:
Gradle gives the campaign no terminal, and the live report would slow it down. `./run.sh` and `./gate.sh`
print a summary at the end: the verdict, the failed steps and the numbers of the gate checklist. For `ramp`, it adds
one line per step, with the highest consumer lag, and names the knee.
After the run, the JUnit report is in `build/test-results/<scenario>/`.

### The workshop story

1. Run `runHttpOnly`: it is green.
2. Move the pool starvation fader on the Chaos Mixer to 9/10.
3. Run `runHttpOnly` again: still green. HTTP is fast, because the service answers when Kafka has the record.
4. Run `runEndToEnd`: it fails. The orders wait in Kafka, the consumer lag grows, and so does the end-to-end p99.

### Where the consumer lag comes from

`kafka-exporter` publishes the lag of every partition, Telegraf reads it every 2 s and writes it to InfluxDB.
The scenarios poll InfluxDB every 5 s on a branch of their own, sum the partitions of the topic `orders` for
the consumer group `persister`, and record the result in the gauge `kafka-consumer-lag`.

The lag says what the HTTP latency hides: the ingest service answers as soon as Kafka has the record, so the
requests stay fast while the orders pile up behind them. It needs InfluxDB: when the lag cannot be read
(`workshop.influx.url` or `workshop.influx.password` is wrong, or InfluxDB is down), the summary of `./run.sh`
and `./gate.sh` turns the verdict red, because a gate that cannot measure must not pass.

`runDlqWatch` is useful in a second terminal while the failure chaos is on.
It stops after `workshop.dlq.count` records. Press Ctrl+C to stop it before.

## Configuration

Give a value with `-P<key>=<value>`:

```shell
./gradlew runEndToEnd -Pworkshop.rate=150 -Pworkshop.duration=60s -Pworkshop.e2e.p99=1s
```

Or with an environment variable: `workshop.e2e.p99` becomes `WORKSHOP_E2E_P99`.
Durations use a unit: `500ms`, `30s`, `2m`.

| Key | Default | Meaning |
|---|---|---|
| `workshop.host` | `localhost` | Host of the platform |
| `workshop.ingest.url` | `http://<workshop.host>:8081` | URL of the ingest service |
| `workshop.kafka.bootstrap` | `<workshop.host>:9094` | Kafka bootstrap servers |
| `workshop.db.host` | `<workshop.host>` | PostgreSQL host (`db-verification`) |
| `workshop.db.port` | `5432` | PostgreSQL port (`db-verification`) |
| `workshop.rate` | `100` (`db-verification`: `50`, `batch`: `10`, when run without `gate.env`) | Orders per second. `./run.sh` and `./gate.sh` pass the value of `gate.env` to every scenario (new orders start at this rate, even when the platform slows down). For `batch`: requests per second. `rate` × `duration` must stay ≤ 30 000: one minion per order, and the campaign accepts at most 30 000 minions (`qalipsis.yml`), so 500 orders/s for 60 s |
| `workshop.duration` | `60s` | Duration of the load |
| `workshop.http.p99` | `200ms` (`batch`: `1s`) | Gate: maximum HTTP p99 |
| `workshop.e2e.p99` | `2s` | Gate: maximum end-to-end p99 |
| `workshop.e2e.timeout` | `30s` | Maximum time to wait for the `orders.persisted` event of an order |
| `workshop.batch.size` | `50` | Orders per batch request |
| `workshop.ramp.start` | `100` | First rate of `ramp` |
| `workshop.ramp.step` | `100` | Rate added at each step of `ramp` |
| `workshop.ramp.max` | `400` | Last rate of `ramp`. The persister handles at most about 300 orders/s, so the knee is in the range |
| `workshop.ramp.hold` | `10s` | Duration of each step of `ramp`. The sum of the rates x hold must stay at or below 30 000. |
| `workshop.max.minions` | `100` | `http-max`: minions sending orders back to back; the rate follows from the latency |
| `workshop.dlq.count` | `100` | Number of DLQ records after which `dlq-watch` stops |
| `workshop.db.user` | `workshop` | PostgreSQL user |
| `workshop.db.password` | `workshop` | PostgreSQL password (`POSTGRES_PASSWORD` in `deploy/.env`) |
| `workshop.influx.enabled` | `true` | Publish meters and events to InfluxDB |
| `workshop.influx.user` | `workshop` | InfluxDB user |
| `workshop.influx.password` | (empty) | InfluxDB password |
| `workshop.influx.url` | `http://<workshop.host>:8086` | URL of InfluxDB |
| `workshop.kafka.max-lag` | `500` | Gate: maximum number of orders waiting in Kafka for the persister (`end-to-end`, `db-verification`, `batch`) |

The other QALIPSIS settings are in `qalipsis.yml`.

