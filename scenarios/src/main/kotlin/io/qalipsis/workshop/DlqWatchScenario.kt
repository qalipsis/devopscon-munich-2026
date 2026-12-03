package io.qalipsis.workshop

import io.qalipsis.api.annotations.Property
import io.qalipsis.api.annotations.Scenario
import io.qalipsis.api.events.EventsLogger
import io.qalipsis.api.executionprofile.immediate
import io.qalipsis.api.meters.steps.counter
import io.qalipsis.api.scenario.scenario
import io.qalipsis.api.steps.onEach
import io.qalipsis.plugins.kafka.consumer.consume
import io.qalipsis.plugins.kafka.kafka
import org.apache.kafka.clients.consumer.OffsetResetStrategy
import org.apache.kafka.common.serialization.Serdes
import java.util.Optional

/**
 * Watches the dead letter topic `orders.dlq` and counts the failed orders by reason.
 *
 * Run it next to another scenario, while chaos is on.
 * Each minion takes one DLQ record, so the scenario stops after `workshop.dlq.count` records.
 * Each record is published as the event `workshop.dlq.record`, tagged with its reason, to InfluxDB.
 */
class DlqWatchScenario {

    @Scenario("dlq-watch", description = "Count the records of orders.dlq by failure reason", version = "1.0")
    fun dlqWatch(
        @Property(Workshop.HOST, Workshop.DEFAULT_HOST) host: String,
        @Property(Workshop.KAFKA_BOOTSTRAP) kafkaBootstrap: Optional<String>,
        @Property(Workshop.DLQ_COUNT, "100") count: Int,
        // QALIPSIS injects its beans in the scenario function: here, the logger of events.
        eventsLogger: EventsLogger,
    ) {
        scenario {
            minionsCount = count
            profile { immediate() }
        }
            .start()
            .kafka()
            .consume {
                name = "consume-dlq"
                bootstrap(Workshop.kafkaBootstrap(host, kafkaBootstrap))
                topics(Workshop.DLQ_TOPIC)
                groupId("qalipsis-dlq-${Workshop.RUN_ID}")
                offsetReset(OffsetResetStrategy.LATEST)
            }
            .flatten(Serdes.String().deserializer(), Serdes.String().deserializer())
            .onEach { result ->
                eventsLogger.warn(
                    "workshop.dlq.record",
                    value = result.record.header(Workshop.ATTEMPTS_HEADER),
                    tags = mapOf("reason" to (result.record.header(Workshop.FAILURE_REASON_HEADER) ?: "unknown")),
                )
            }
            .counter("dlq-records") { _, _ -> 1.0 }
    }
}
