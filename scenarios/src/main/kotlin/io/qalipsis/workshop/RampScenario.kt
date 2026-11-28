package io.qalipsis.workshop

import io.qalipsis.api.annotations.Property
import io.qalipsis.api.annotations.Scenario
import io.qalipsis.api.executionprofile.MinionsStartingLine
import io.qalipsis.api.executionprofile.define
import io.qalipsis.api.meters.steps.timer
import io.qalipsis.api.scenario.scenario
import io.qalipsis.api.steps.returns
import java.time.Duration
import java.util.Optional

/**
 * Increases the rate step by step, to find the knee: the rate where the end-to-end latency starts to grow fast.
 *
 * Rates: `workshop.ramp.start`, then + `workshop.ramp.step` until `workshop.ramp.max`.
 * Each rate lasts `workshop.ramp.hold`. There is no latency gate: read the curves in InfluxDB.
 * The sum of all rates x hold must stay at or below 30 000 minions (defaults: 10 000).
 * Like the other scenarios, a minion sends one order and is not replayed: the rates stay what they are set to,
 * even when the platform slows down. A profile of stages would replay the minions and multiply the rates.
 * Orders that are not persisted within `workshop.e2e.timeout` still fail the campaign.
 */
class RampScenario {

    @Scenario("ramp", description = "Stepwise ramp-up of the end-to-end flow", version = "1.0")
    fun ramp(
        @Property(Workshop.HOST, Workshop.DEFAULT_HOST) host: String,
        @Property(Workshop.INGEST_URL) ingestUrl: Optional<String>,
        @Property(Workshop.KAFKA_BOOTSTRAP) kafkaBootstrap: Optional<String>,
        @Property(Workshop.RAMP_START, "100") start: Int,
        @Property(Workshop.RAMP_STEP, "100") step: Int,
        @Property(Workshop.RAMP_MAX, "400") max: Int,
        @Property(Workshop.RAMP_HOLD, "10s") hold: Duration,
        @Property(Workshop.E2E_TIMEOUT, Workshop.DEFAULT_E2E_TIMEOUT) timeout: Duration,
        @Property(Workshop.INFLUX_URL) influxUrl: Optional<String>,
        @Property(Workshop.INFLUX_USER, Workshop.DEFAULT_INFLUX_USER) influxUser: String,
        @Property(Workshop.INFLUX_PASSWORD, "") influxPassword: String,
    ) {
        val startingLines = rampStartingLines((start..max step step).toList(), hold)

        val workshop = scenario {
            minionsCount = startingLines.sumOf { it.count }
            profile {
                val lines = startingLines.iterator()
                define { _, _, _ -> lines.next() }
            }
            ingestClient(Workshop.ingestUrl(host, ingestUrl))
        }

        // No gate here either: the lag is one of the curves that shows the knee, next to the end-to-end latency.
        workshop.consumerLag(Workshop.influxUrl(host, influxUrl), influxUser, influxPassword)

        workshop
            .start()
            .returns { }
            .oneOrderPerSecond { Orders.random() }
            .postOrder()
            .verifyAccepted()
            .timer("http-latency") { _, result -> result.httpLatency() }
            .awaitPersisted(Workshop.kafkaBootstrap(host, kafkaBootstrap), timeout)
            .timer("end-to-end-latency") { _, (http, persisted) -> endToEndLatency(http.input, persisted.record) }
    }
}

/** For each rate, the minions to start every 100 ms (or less often below 10/s) during [hold], one after the other. */
private fun rampStartingLines(rates: List<Int>, hold: Duration): List<MinionsStartingLine> =
    rates.flatMap { rate ->
        val (periodMs, minions) = startBatch(rate)
        List((hold.toMillis() / periodMs).toInt()) { MinionsStartingLine(minions, periodMs) }
    }.mapIndexed { index, line -> if (index == 0) line.copy(offsetMs = 0) else line }
