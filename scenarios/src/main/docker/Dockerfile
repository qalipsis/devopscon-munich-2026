# syntax=docker/dockerfile:1.7
# QALIPSIS with the workshop scenarios and the web interface: ghcr.io/qalipsis/devopscon-munich-2026-qalipsis.
# Published by .github/workflows/qalipsis-image.yml; run by deploy/compose.qalipsis.yaml.
# Same layout as the bootstrap project: the QALIPSIS base image runs the libraries copied to /app/libs.
ARG QALIPSIS_BASE_TAG=snapshot-alpine

# Same JDK as the Kotlin toolchain of build.gradle.kts, so Gradle does not download another one.
FROM eclipse-temurin:21-jdk AS builder
WORKDIR /src
COPY . .
RUN --mount=type=cache,target=/root/.gradle,sharing=locked \
    ./gradlew installDist --no-daemon --console=plain -x test

FROM ghcr.io/qalipsis/base:${QALIPSIS_BASE_TAG}
COPY --from=builder /src/build/install/workshop-scenarios/lib /app/libs
# Configuration for the containers of the workshop network only; the Gradle project keeps qalipsis.yml.
COPY src/main/docker/qalipsis.yml /app/config/qalipsis.yml
EXPOSE 8400
# --persistent: the GUI needs the database to create campaigns, reports and data series.
CMD ["--gui", "--persistent"]
