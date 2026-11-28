import io.qalipsis.gradle.bootstrap.tasks.RunQalipsis
import java.time.Duration

plugins {
    id("io.qalipsis.bootstrap") version "0.1.6"
}

description = "QALIPSIS scenarios of the DevOpsCon Munich 2026 workshop"
group = "io.qalipsis.workshop"
version = "1.0.0"

// JDK 21, like the QALIPSIS base image that runs the scenarios. Gradle downloads it when it is missing.
kotlin {
    jvmToolchain(21)
}

qalipsis {
    plugins {
        http()
        apacheKafka()
        sql()
        influxDb()
        // Meters and events in PostgreSQL, for the data series of the web interface of the QALIPSIS image.
        timescaleDb()
    }
}

dependencies {
    // Writes the orders as JSON.
    implementation("com.fasterxml.jackson.module:jackson-module-kotlin")
}

// Every Gradle property that starts with "workshop." goes to QALIPSIS, e.g. -Pworkshop.host=192.168.1.20
val workshopConfiguration = project.properties
    .filterKeys { it.startsWith("workshop.") }
    .mapValues { (_, value) -> value.toString() }

// A duration of the workshop configuration: 500ms, 30s, 2m, 1h.
fun durationOf(value: String): Duration {
    val (amount, unit) = Regex("""(\d+)(ms|s|m|h)""").matchEntire(value.trim())?.destructured
        ?: error("'$value' is not a duration such as 500ms, 30s or 2m")
    return when (unit) {
        "ms" -> Duration.ofMillis(amount.toLong())
        "s" -> Duration.ofSeconds(amount.toLong())
        "m" -> Duration.ofMinutes(amount.toLong())
        else -> Duration.ofHours(amount.toLong())
    }
}

// Safety net: a campaign ends at the latest after its duration plus the wait for the last order. A run that
// takes much longer is stuck (a load generator that cannot keep up), so Gradle stops it and the gate fails,
// instead of blocking the pipeline. The margin covers the start of QALIPSIS and the end of the campaign.
val campaignTimeout: Duration = durationOf(workshopConfiguration["workshop.duration"] ?: "60s")
    .plus(durationOf(workshopConfiguration["workshop.e2e.timeout"] ?: "30s"))
    .plusMinutes(2)

// The scenarios of this state of the repository, as in SCENARIOS of scripts/lib.sh.
val scenarioNames: List<String> = listOf(
    "http-only",
    "http-max",
    "end-to-end",
    "db-verification",
    "dlq-watch",
    "batch",
    "ramp",
)

// One task per scenario: ./gradlew runHttpOnly, ./gradlew runEndToEnd, ...
scenarioNames.forEach { scenarioName ->
    val taskName = "run" + scenarioName.split('-').joinToString("") { it.replaceFirstChar(Char::uppercase) }
    // Created eagerly: the RunQalipsis task needs to be created while the project is evaluated.
    tasks.create<RunQalipsis>(taskName) {
        description = "Runs the QALIPSIS scenario $scenarioName"
        timeout.set(campaignTimeout)
        scenarios(scenarioName)
        configuration(
            workshopConfiguration + mapOf(
                // The live report draws on a terminal, and Gradle gives the campaign none: without one, its
                // renderer keeps a core busy and the minions start late. ./gate.sh prints a summary instead.
                "report.export.console-live.enabled" to "false",
                "report.export.junit.enabled" to "true",
                "report.export.junit.folder" to layout.buildDirectory.dir("test-results/$scenarioName").get().asFile.path,
            )
        )
    }
}
