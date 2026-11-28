package io.qalipsis.workshop

import io.qalipsis.api.annotations.Property
import io.qalipsis.api.annotations.Scenario
import io.qalipsis.api.executionprofile.CompletionMode
import io.qalipsis.api.executionprofile.stages
import io.qalipsis.api.meters.steps.timer
import io.qalipsis.api.scenario.scenario
import io.qalipsis.api.steps.returns
import java.time.Duration
import java.util.Optional

private val RAMP_UP: Duration = Duration.ofSeconds(1)
private const val ALL_MINIONS = 100.0

/**
 * Sends orders as fast as the ingest service answers: a closed model, without a pace.
 *
 * Each of the `workshop.max.minions` minions sends its next order as soon as the previous one is answered, until
 * `workshop.duration` is over. The rate is not set: it is what the platform sustains, minions ÷ HTTP latency.
 * The same happens in the web interface, whatever its stages say. There is no gate: read the rate and the latency.
 */
class HttpMaxScenario {

    @Scenario("http-max", description = "POST /orders as fast as possible, no gate", version = "1.0")
    fun httpMax(
        @Property(Workshop.HOST, Workshop.DEFAULT_HOST) host: String,
        @Property(Workshop.INGEST_URL) ingestUrl: Optional<String>,
        @Property(Workshop.MAX_MINIONS, "100") minions: Int,
        @Property(Workshop.DURATION, Workshop.DEFAULT_DURATION) duration: Duration,
    ) {
        scenario {
            minionsCount = minions
            // One stage: the minions start within a second, then are replayed until the end of the duration.
            profile { stages(CompletionMode.GRACEFUL) { stage(ALL_MINIONS, RAMP_UP, duration) } }
            ingestClient(Workshop.ingestUrl(host, ingestUrl))
        }
            .start()
            .returns { Orders.random() }
            .postOrder()
            .verifyAccepted()
            .timer("http-latency") { _, result -> result.httpLatency() }
    }
}
