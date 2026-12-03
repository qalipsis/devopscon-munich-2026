package io.qalipsis.workshop

import java.util.Optional
import java.util.UUID

/**
 * Configuration keys and fixed values of the workshop platform.
 *
 * Set a key with `-Pworkshop.rate=200` on the Gradle command line,
 * or with the environment variable `WORKSHOP_RATE=200`.
 */
object Workshop {

    const val HOST = "workshop.host"
    /** Full URL of the ingest service; default `http://<workshop.host>:8081`. */
    const val INGEST_URL = "workshop.ingest.url"
    /** Kafka bootstrap servers; default `<workshop.host>:9094`. */
    const val KAFKA_BOOTSTRAP = "workshop.kafka.bootstrap"
    /** PostgreSQL host; default `workshop.host`. */
    const val DB_HOST = "workshop.db.host"
    const val DB_PORT = "workshop.db.port"
    const val RATE = "workshop.rate"
    const val DURATION = "workshop.duration"
    const val HTTP_P99 = "workshop.http.p99"
    const val E2E_P99 = "workshop.e2e.p99"
    const val E2E_TIMEOUT = "workshop.e2e.timeout"
    const val DB_USER = "workshop.db.user"
    const val DB_PASSWORD = "workshop.db.password"
    const val BATCH_SIZE = "workshop.batch.size"
    const val DLQ_COUNT = "workshop.dlq.count"
    const val RAMP_START = "workshop.ramp.start"
    const val RAMP_STEP = "workshop.ramp.step"
    const val RAMP_MAX = "workshop.ramp.max"
    const val RAMP_HOLD = "workshop.ramp.hold"
    /** `http-max`: number of minions that send orders back to back. */
    const val MAX_MINIONS = "workshop.max.minions"
    /** URL of InfluxDB; default `http://<workshop.host>:8086`. */
    const val INFLUX_URL = "workshop.influx.url"
    const val INFLUX_USER = "workshop.influx.user"
    const val INFLUX_PASSWORD = "workshop.influx.password"
    /** Gate: maximum number of orders waiting in Kafka for the persister. */
    const val MAX_LAG = "workshop.kafka.max-lag"

    const val DEFAULT_HOST = "localhost"
    const val DEFAULT_DURATION = "60s"
    const val DEFAULT_HTTP_P99 = "200ms"
    const val DEFAULT_E2E_P99 = "2s"
    const val DEFAULT_E2E_TIMEOUT = "30s"
    const val DEFAULT_INFLUX_USER = "workshop"
    const val DEFAULT_MAX_LAG = "500"

    const val INGEST_PORT = 8081
    const val KAFKA_PORT = 9094
    const val INFLUX_PORT = 8086
    const val INFLUX_ORG = "qalipsis"
    const val INFLUX_BUCKET = "workshop"
    const val DEFAULT_DB_PORT = "5432"
    const val DATABASE = "workshop"

    const val ORDERS_TOPIC = "orders"
    const val PERSISTED_TOPIC = "orders.persisted"
    const val DLQ_TOPIC = "orders.dlq"

    /** Consumer group of the persister service, as seen by kafka-exporter. */
    const val PERSISTER_GROUP = "persister"
    const val CORRELATION_HEADER = "x-correlation-id"
    const val FAILURE_REASON_HEADER = "x-failure-reason"
    const val ATTEMPTS_HEADER = "x-attempts"

    /**
     * Prefix of every correlation id sent by this run.
     * Many attendees share the same topics: the prefix lets us keep only our own events.
     */
    val RUN_ID: String = UUID.randomUUID().toString().substring(0, 8)

    fun ingestUrl(host: String, url: Optional<String>): String = url.orElse("http://$host:$INGEST_PORT")

    fun kafkaBootstrap(host: String, bootstrap: Optional<String>): String = bootstrap.orElse("$host:$KAFKA_PORT")

    fun influxUrl(host: String, url: Optional<String>): String = url.orElse("http://$host:$INFLUX_PORT")
}
