package io.qalipsis.workshop

import io.qalipsis.api.annotations.Property
import io.qalipsis.api.annotations.Scenario
import io.qalipsis.api.meters.steps.timer
import io.qalipsis.api.scenario.scenario
import io.qalipsis.api.steps.returns
import io.qalipsis.api.steps.verify
import io.qalipsis.plugins.sql.dialect.Protocol
import io.qalipsis.plugins.sql.search.search
import io.qalipsis.plugins.sql.sql
import java.math.BigDecimal
import java.time.Duration
import java.util.Optional

/**
 * Checks that the database agrees with the events.
 *
 * Each minion sends an order and waits for its `orders.persisted` event. Then it reads the row
 * with the same correlation id in PostgreSQL and compares it with the order it sent.
 * A missing row or a wrong value fails the minion.
 *
 * We wait for the event first: the persister sends it after the commit, so the row must be visible.
 */
class DbVerificationScenario {

    @Scenario("db-verification", description = "POST /orders, then read the row in PostgreSQL", version = "1.0")
    fun dbVerification(
        @Property(Workshop.HOST, Workshop.DEFAULT_HOST) host: String,
        @Property(Workshop.INGEST_URL) ingestUrl: Optional<String>,
        @Property(Workshop.KAFKA_BOOTSTRAP) kafkaBootstrap: Optional<String>,
        @Property(Workshop.DB_HOST) dbHost: Optional<String>,
        @Property(Workshop.DB_PORT, Workshop.DEFAULT_DB_PORT) dbPort: Int,
        @Property(Workshop.RATE, "50") rate: Int,
        @Property(Workshop.DURATION, Workshop.DEFAULT_DURATION) duration: Duration,
        @Property(Workshop.E2E_TIMEOUT, Workshop.DEFAULT_E2E_TIMEOUT) timeout: Duration,
        @Property(Workshop.DB_USER, "workshop") dbUser: String,
        @Property(Workshop.DB_PASSWORD, "workshop") dbPassword: String,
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

        workshop.consumerLagGate(Workshop.influxUrl(host, influxUrl), influxUser, influxPassword, maxLag)

        workshop
            .start()
            .returns { }
            .oneOrderPerSecond { Orders.random() }
            .postOrder()
            .verifyAccepted()
            .awaitPersisted(Workshop.kafkaBootstrap(host, kafkaBootstrap), timeout)
            .sql()
            .search {
                name = "read-order-row"
                protocol(Protocol.POSTGRESQL)
                connection {
                    this.host = dbHost.orElse(host)
                    port = dbPort
                    database = Workshop.DATABASE
                    username = dbUser
                    password = dbPassword
                    // The minions share the pool; 1 connection (default) would queue the checks.
                    maxSize = DB_POOL_SIZE
                }
                query { _, _ -> "select customer_id, total, attempts from orders where correlation_id = ?" }
                parameters { _, (http, _) -> listOf(http.input.correlationId) }
            }
            .verify { result ->
                val order = result.input.first.input
                val row = checkNotNull(result.records.singleOrNull()?.value) { "No row for ${order.correlationId}" }
                check(row["customer_id"] == order.customerId) { "Wrong customer_id ${row["customer_id"]}" }
                check((row["total"] as BigDecimal).compareTo(order.total) == 0) { "Wrong total ${row["total"]}" }
            }.configure {
                name = "verify-order-row"
            }
            .timer("db-check-latency") { _, result -> endToEndLatency(result.input.first.input, result.input.second.record) }
    }
}

private const val DB_POOL_SIZE = 4
