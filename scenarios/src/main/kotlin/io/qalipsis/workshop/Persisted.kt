package io.qalipsis.workshop

import io.qalipsis.api.scenario.ScenarioSpecification
import io.qalipsis.api.steps.StepSpecification
import io.qalipsis.api.steps.filter
import io.qalipsis.api.steps.filterNotNull
import io.qalipsis.api.steps.innerJoin
import io.qalipsis.plugins.http.HttpResult
import io.qalipsis.plugins.kafka.consumer.KafkaConsumerRecord
import io.qalipsis.plugins.kafka.consumer.consume
import io.qalipsis.plugins.kafka.kafka
import java.time.Duration
import org.apache.kafka.clients.consumer.OffsetResetStrategy
import org.apache.kafka.common.serialization.Serdes

/**
 * Waits for the `orders.persisted` event of the order, and outputs the HTTP result with the event.
 *
 * A minion that does not receive its event within [timeout] fails: this is how we detect lost orders.
 */
fun StepSpecification<*, HttpResult<OrderRequest, OrderAccepted>, *>.awaitPersisted(kafkaBootstrap: String, timeout: Duration) =
    innerJoin()
        .using { it.value.input.correlationId }
        .on { scenario -> scenario.persistedEvents(kafkaBootstrap) }
        .having { it.value.record.header(Workshop.CORRELATION_HEADER) }
        .configure {
            name = "await-persisted"
            timeout(timeout)
            // Events without a waiting minion are dropped after this time, so the memory stays small.
            cacheTimeout = timeout
        }
        .filterNotNull()

/** Reads the `orders.persisted` events of this run only. */
private fun ScenarioSpecification.persistedEvents(kafkaBootstrap: String) =
    kafka()
        .consume {
            name = "consume-persisted"
            bootstrap(kafkaBootstrap)
            topics(Workshop.PERSISTED_TOPIC)
            // One group per run: each run receives all the events, and does not share them with other attendees.
            groupId("qalipsis-${Workshop.RUN_ID}")
            // Only new events. The consumer joins its group during `campaign.start-offset` (qalipsis.yml).
            offsetReset(OffsetResetStrategy.LATEST)
        }
        .flatten(Serdes.String().deserializer(), Serdes.String().deserializer())
        .filter { it.record.header(Workshop.CORRELATION_HEADER)?.startsWith(Workshop.RUN_ID) == true }

/** Time from the creation of the order to the reception of its `orders.persisted` event, on this machine's clock. */
fun endToEndLatency(order: OrderRequest, persisted: KafkaConsumerRecord<*, *>): Duration =
    Duration.ofMillis(persisted.consumedTimestamp - order.createdAt.toEpochMilli())

fun KafkaConsumerRecord<*, *>.header(name: String): String? = headers[name]?.decodeToString()
