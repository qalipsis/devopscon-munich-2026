package io.qalipsis.workshop

import io.qalipsis.api.annotations.Property
import io.qalipsis.api.annotations.Scenario
import io.qalipsis.api.meters.steps.timer
import io.qalipsis.api.scenario.scenario
import io.qalipsis.api.steps.returns
import java.time.Duration
import java.util.Optional

/**
 * The hero scenario of the workshop.
 *
 * Each minion sends an order, then waits for its `orders.persisted` event in Kafka.
 * QALIPSIS joins the HTTP response and the event on the correlation id,
 * and measures the time between the order and the event: the end-to-end latency.
 *
 * Gates: the end-to-end p99 must stay below `workshop.e2e.p99`,
 * and every order must be persisted within `workshop.e2e.timeout` (no lost order).
 */
class EndToEndScenario {

    @Scenario("end-to-end", description = "POST /orders + orders.persisted, gate on the end-to-end p99", version = "1.0")
    fun endToEnd(
        @Property(Workshop.HOST, Workshop.DEFAULT_HOST) host: String,
        @Property(Workshop.INGEST_URL) ingestUrl: Optional<String>,
        @Property(Workshop.KAFKA_BOOTSTRAP) kafkaBootstrap: Optional<String>,
        @Property(Workshop.RATE, "100") rate: Int,
        @Property(Workshop.DURATION, Workshop.DEFAULT_DURATION) duration: Duration,
        @Property(Workshop.E2E_P99, Workshop.DEFAULT_E2E_P99) endToEndP99: Duration,
        @Property(Workshop.E2E_TIMEOUT, Workshop.DEFAULT_E2E_TIMEOUT) timeout: Duration,
        @Property(Workshop.INFLUX_URL) influxUrl: Optional<String>,
        @Property(Workshop.INFLUX_USER, Workshop.DEFAULT_INFLUX_USER) influxUser: String,
        @Property(Workshop.INFLUX_PASSWORD, "") influxPassword: String,
        @Property(Workshop.MAX_LAG, Workshop.DEFAULT_MAX_LAG) maxLag: Int,
    ) {
        val workshop = scenario {
            minionsCount = minionsFor(rate, duration)
            profile { constantRate(rate) }
            ingestClient(Workshop.ingestUrl(host, ingestUrl))
        }

        // Second gate, on its own branch: the orders must not pile up in Kafka while the latencies stay green.
        workshop.consumerLagGate(Workshop.influxUrl(host, influxUrl), influxUser, influxPassword, maxLag)

        workshop
            .start()
            .returns { }
            .oneOrderPerSecond { Orders.random() }
            .postOrder()
            .verifyAccepted()
            // No gate here: we only show the HTTP latency next to the end-to-end latency.
            .timer("http-latency") { _, result -> result.httpLatency() }
            .awaitPersisted(Workshop.kafkaBootstrap(host, kafkaBootstrap), timeout)
            .timer("end-to-end-latency") { _, (http, persisted) -> endToEndLatency(http.input, persisted.record) }
            .shouldSatisfy { percentile(99.0).isLessThan(endToEndP99) }
    }
}
