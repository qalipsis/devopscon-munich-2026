package io.qalipsis.workshop

import io.qalipsis.api.scenario.ExecutionProfileSpecification
import io.qalipsis.api.executionprofile.regular
import io.qalipsis.api.scenario.ConfigurableScenarioSpecification
import io.qalipsis.api.steps.StepSpecification
import io.qalipsis.api.steps.constantPace
import io.qalipsis.api.steps.map
import io.qalipsis.api.steps.verify
import io.qalipsis.plugins.http.ConnectionStrategyType
import io.qalipsis.plugins.http.HttpResult
import io.qalipsis.plugins.http.configuration.defaults
import io.qalipsis.plugins.http.http
import io.qalipsis.plugins.http.httpApache
import io.qalipsis.plugins.http.request.HttpMethod
import java.time.Duration
import org.apache.hc.core5.http.ContentType

private const val HTTP_ACCEPTED = 202
private const val MAX_HTTP_CONNECTIONS = 100
private const val MAX_MINIONS = 30_000
private const val BATCH_PERIOD_MS = 100L
private const val BATCHES_PER_SECOND = 10
private const val MILLIS_PER_SECOND = 1_000L
private val ORDER_PERIOD: Duration = Duration.ofSeconds(1)

/** One minion per order. QALIPSIS accepts at most [MAX_MINIONS] minions per campaign (qalipsis.yml). */
fun minionsFor(ratePerSecond: Int, duration: Duration): Int {
    val minions = ratePerSecond * duration.seconds
    require(minions <= MAX_MINIONS) { "rate x duration = $minions orders, but a campaign is limited to $MAX_MINIONS minions" }
    return minions.toInt()
}

/**
 * Starts [ratePerSecond] new minions per second, in small batches every 100 ms.
 * Each minion sends one order and is not replayed, so the load is an open model: the rate stays the same
 * when the platform slows down (a stage profile would replay the minions and lower the rate).
 */
fun ExecutionProfileSpecification.constantRate(ratePerSecond: Int) =
    startBatch(ratePerSecond).let { (periodMs, minions) -> regular(periodMs, minions) }

/** How [ratePerSecond] minions are started each second: every `first` milliseconds, `second` minions. */
fun startBatch(ratePerSecond: Int): Pair<Long, Int> =
    if (ratePerSecond >= BATCHES_PER_SECOND) BATCH_PERIOD_MS to ratePerSecond / BATCHES_PER_SECOND
    else MILLIS_PER_SECOND / ratePerSecond.coerceAtLeast(1) to 1

/**
 * Lets each minion send at most one order per second, then creates its order with [order].
 *
 * From the command line, a minion sends one order and stops: the pace only delays its order by one second. The web
 * interface knows only stages, which replay every minion until the end of the stage: without a pace, a minion would
 * send its next order as soon as the previous one is answered, thousands per second. With it, a stage sends as many
 * orders per second as it has minions, as long as one order takes less than a second.
 *
 * The order is created after the pace, so the latencies measured from its creation do not include the wait.
 */
fun <I, O> StepSpecification<*, I, *>.oneOrderPerSecond(order: () -> O) = constantPace(ORDER_PERIOD).map { order() }

/** Default HTTP client for all the HTTP steps of the scenario. */
fun ConfigurableScenarioSpecification.ingestClient(ingestUrl: String) {
    httpApache().defaults {
        connect {
            url(ingestUrl)
            // The minions share one pool of connections, like a real client.
            // WARMUP would open connections for every minion before the start: too many at high rates.
            connectionStrategy {
                shared = true
                strategyType = ConnectionStrategyType.POOL
            }
            maxConnPerRoute = MAX_HTTP_CONNECTIONS
            maxConnTotal = MAX_HTTP_CONNECTIONS
        }
    }
}

/** Sends the order with `POST /orders` and reads the JSON response as [OrderAccepted]. */
fun StepSpecification<*, OrderRequest, *>.postOrder() =
    httpApache()
        .http {
            name = "post-order"
            request { _, order ->
                simple(HttpMethod.POST, "/orders").body(Orders.toJson(order), ContentType.APPLICATION_JSON)
            }
        }
        .deserialize(OrderAccepted::class)

/** Fails the minion when the HTTP status is not 202. */
fun <I, O> StepSpecification<*, HttpResult<I, O>, *>.verifyAccepted() =
    verify { result ->
        val status = result.response?.code
        check(status == HTTP_ACCEPTED) { "Expected HTTP $HTTP_ACCEPTED, got ${status ?: result.cause}" }
    }.configure {
        name = "verify-accepted"
    }

/** HTTP latency, as measured by the HTTP plugin. */
fun HttpResult<*, *>.httpLatency(): Duration = meters.timeToLastByte ?: Duration.ZERO
