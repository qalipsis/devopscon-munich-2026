package io.qalipsis.workshop

import com.fasterxml.jackson.annotation.JsonIgnore
import com.fasterxml.jackson.annotation.JsonIgnoreProperties
import com.fasterxml.jackson.module.kotlin.jacksonObjectMapper
import java.math.BigDecimal
import java.math.RoundingMode
import java.time.Instant
import java.util.UUID
import kotlin.random.Random

/** Body of `POST /orders` (SPEC §8.1). */
data class OrderRequest(
    val customerId: String,
    val currency: String,
    val correlationId: String,
    val items: List<OrderItem>,
) {
    /** Time when the scenario created the order, on this machine's clock. Not sent. */
    @get:JsonIgnore
    val createdAt: Instant = Instant.now()

    @get:JsonIgnore
    val total: BigDecimal
        get() = items.sumOf { it.unitPrice * it.qty.toBigDecimal() }
}

data class OrderItem(val sku: String, val qty: Int, val unitPrice: BigDecimal)

/** Body of the `202 Accepted` response. */
@JsonIgnoreProperties(ignoreUnknown = true)
data class OrderAccepted(val id: String, val correlationId: String, val receivedAt: String)

object Orders {

    private val SKUS = listOf("QX-11", "QX-12", "QX-27", "QZ-03", "QZ-40")
    private const val CUSTOMERS = 10_000
    private const val MAX_ITEMS = 3
    private const val MAX_QTY = 5
    private const val MAX_PRICE = 100.0

    private val json = jacksonObjectMapper()

    /** Creates a valid order with a unique correlation id. */
    fun random() = OrderRequest(
        customerId = "c-%04d".format(Random.nextInt(CUSTOMERS)),
        currency = "EUR",
        correlationId = "${Workshop.RUN_ID}-${UUID.randomUUID()}",
        items = List(Random.nextInt(1, MAX_ITEMS + 1)) {
            OrderItem(
                sku = SKUS.random(),
                qty = Random.nextInt(1, MAX_QTY + 1),
                unitPrice = Random.nextDouble(1.0, MAX_PRICE).toBigDecimal().setScale(2, RoundingMode.HALF_UP),
            )
        },
    )

    fun toJson(value: Any): String = json.writeValueAsString(value)
}
