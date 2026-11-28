package io.qalipsis.workshop

import io.qalipsis.api.annotations.Property
import io.qalipsis.api.annotations.Scenario
import io.qalipsis.api.meters.steps.timer
import io.qalipsis.api.scenario.scenario
import io.qalipsis.api.steps.returns
import java.time.Duration
import java.util.Optional

/**
 * Sends orders to the ingest service and checks only the HTTP answer.
 *
 * This scenario stays green while the backend burns: HTTP is fast, because the service answers
 * as soon as Kafka has the record. Compare it with `end-to-end`.
 */
class HttpOnlyScenario {

    @Scenario("http-only", description = "POST /orders, gate on the HTTP p99", version = "1.0")
    fun httpOnly(
        @Property(Workshop.HOST, Workshop.DEFAULT_HOST) host: String,
        @Property(Workshop.INGEST_URL) ingestUrl: Optional<String>,
        @Property(Workshop.RATE, "100") rate: Int,
        @Property(Workshop.DURATION, Workshop.DEFAULT_DURATION) duration: Duration,
        @Property(Workshop.HTTP_P99, Workshop.DEFAULT_HTTP_P99) httpP99: Duration,
    ) {
        scenario {
            // One minion = one order. The profile spreads the minions evenly over the duration.
            minionsCount = minionsFor(rate, duration)
            profile { constantRate(rate) }
            ingestClient(Workshop.ingestUrl(host, ingestUrl))
        }
            .start()
            .returns { }
            .oneOrderPerSecond { Orders.random() }
            .postOrder()
            .verifyAccepted()
            // A meter with an expectation is a gate: the campaign fails when the expectation is not met.
            .timer("http-latency") { _, result -> result.httpLatency() }
            .shouldSatisfy { percentile(99.0).isLessThan(httpP99) }
    }
}
