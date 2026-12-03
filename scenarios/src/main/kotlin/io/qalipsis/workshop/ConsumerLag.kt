package io.qalipsis.workshop

import com.influxdb.query.FluxRecord
import io.qalipsis.api.meters.steps.GaugeMeterStepSpecification
import io.qalipsis.api.meters.steps.gauge
import io.qalipsis.api.scenario.ScenarioSpecification
import io.qalipsis.plugins.influxdb.influxdb
import io.qalipsis.plugins.influxdb.poll.poll
import java.time.Duration

private val LAG_POLL_DELAY: Duration = Duration.ofSeconds(5)

/**
 * Sum of the lag of the partitions of `orders` for the consumer group of the persister, as published every 2 s
 * by kafka-exporter through Telegraf.
 *
 * The records are grouped by instant before being summed, so the step receives one value per sampling instant,
 * and the poll step uses `_time` to read only what is new since the previous poll.
 */
private val CONSUMER_LAG_QUERY = """
    from(bucket: "${Workshop.INFLUX_BUCKET}")
      |> range(start: -30s)
      |> filter(fn: (r) => r._measurement == "kafka_consumergroup_lag")
      |> filter(fn: (r) => r.consumergroup == "${Workshop.PERSISTER_GROUP}" and r.topic == "${Workshop.ORDERS_TOPIC}")
      |> group(columns: ["_time"])
      |> sum()
""".trimIndent()

/**
 * Reads the consumer lag of the persister from InfluxDB and records it in the gauge `kafka-consumer-lag`.
 *
 * The lag is the number of orders already in Kafka that the persister has not read yet. It is the first signal
 * that says whether the platform keeps up with the load: the HTTP answers stay fast while the lag grows, because
 * the ingest service answers as soon as Kafka has the record.
 *
 * This branch of the scenario runs next to the load, on its own: it sends no order and polls InfluxDB every
 * [LAG_POLL_DELAY].
 */
fun ScenarioSpecification.consumerLag(
    influxUrl: String,
    influxUser: String,
    influxPassword: String,
): GaugeMeterStepSpecification<FluxRecord> =
    influxdb()
        .poll {
            name = "poll-consumer-lag"
            connect {
                server(influxUrl, Workshop.INFLUX_BUCKET, Workshop.INFLUX_ORG)
                basic(influxUser, influxPassword)
            }
            query(CONSUMER_LAG_QUERY)
            pollDelay(LAG_POLL_DELAY)
        }
        .flatten()
        // The gauge step sets the value of the gauge (QALI-733, QALIPSIS 0.18.5): it holds the lag itself.
        .gauge("kafka-consumer-lag") { _, record -> (record.value as Number).toDouble() }

/**
 * Same as [consumerLag], plus the gate: the campaign fails when the lag exceeds [maxLag] orders.
 */
fun ScenarioSpecification.consumerLagGate(
    influxUrl: String,
    influxUser: String,
    influxPassword: String,
    maxLag: Int,
) = consumerLag(influxUrl, influxUser, influxPassword)
    .shouldSatisfy { value.isLessThan(maxLag.toDouble()) }
