package io.qalipsis.workshop

import io.qalipsis.api.annotations.Property
import io.qalipsis.api.annotations.Scenario
import io.qalipsis.api.meters.steps.timer
import io.qalipsis.api.scenario.scenario
import io.qalipsis.api.steps.returns
import io.qalipsis.plugins.http.http
import io.qalipsis.plugins.http.httpApache
import io.qalipsis.plugins.http.request.HttpMethod
import java.time.Duration
import java.util.Optional
import org.apache.hc.core5.http.ContentType

/**
 * Sends batches of orders with `POST /orders/batch`.
 *
 * `workshop.rate` is the number of requests per second here.
 * The number of orders per second is `workshop.rate` x `workshop.batch.size`.
 */
class BatchScenario {

    @Scenario("batch", description = "POST /orders/batch, gate on the HTTP p99", version = "1.0")
    fun batch(
        @Property(Workshop.HOST, Workshop.DEFAULT_HOST) host: String,
        @Property(Workshop.INGEST_URL) ingestUrl: Optional<String>,
        @Property(Workshop.RATE, "10") rate: Int,
        @Property(Workshop.DURATION, Workshop.DEFAULT_DURATION) duration: Duration,
        @Property(Workshop.BATCH_SIZE, "50") batchSize: Int,
        @Property(Workshop.HTTP_P99, "1s") httpP99: Duration,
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

        // A batch request answers fast whatever the backend does: the lag is what tells the truth.
        workshop.consumerLagGate(Workshop.influxUrl(host, influxUrl), influxUser, influxPassword, maxLag)

        workshop
            .start()
            .returns { }
            .oneOrderPerSecond { List(batchSize) { Orders.random() } }
            .httpApache()
            .http {
                name = "post-batch"
                request { _, orders ->
                    simple(HttpMethod.POST, "/orders/batch").body(Orders.toJson(orders), ContentType.APPLICATION_JSON)
                }
            }
            .verifyAccepted()
            .timer("http-batch-latency") { _, result -> result.httpLatency() }
            .shouldSatisfy { percentile(99.0).isLessThan(httpP99) }
    }
}
