# Green API load test but lagging consumers – CI performance gates for distributed and asynchronous platforms — DevOpsCon Munich 2026

A 120-minute hands-on workshop: a load test becomes a gate, and the gate becomes a pipeline job that fails.

Everything you need is in this repository. The sandbox runs on your laptop, from published container
images — nothing is compiled to start it, and no account is needed anywhere.

## Before the workshop

Run the pre-flight check at home, before the day: <https://github.com/qalipsis/devopscon-munich-2026-pre-flight>.
It checks your computer, downloads the images (about 7 GB) and prepares Gradle, so this repository starts
in minutes in the room. Docker is the only thing you need; on Windows, use Git Bash or WSL2.

## The sandbox

`ingest-service` accepts orders over HTTP and writes them to Kafka. `persister-service` consumes them and
writes them to PostgreSQL, with a connection pool, retries and a dead-letter topic. The **Chaos Mixer**
breaks it on purpose, with five faders and a few saved scenes.

The property the whole workshop turns on: **the HTTP side stays fast while the asynchronous side breaks.**
`ingest-service` answers as soon as Kafka has the record.

| | URL |
|---|---|
| **Wizard** | http://localhost:1313: every step of the workshop. Keep it open |
| QALIPSIS | http://localhost:8400 |
| Chaos Mixer | http://localhost:8080 (the token is printed by `./up.sh`) |
| Ingest API | http://localhost:8081/orders |
| InfluxDB | http://localhost:8086 |
| Jaeger | http://localhost:16686 |

## The commands

| Command | What it does |
|---|---|
| `./up.sh` | Starts the sandbox, QALIPSIS and the wizard. Prints the URLs and the Chaos Mixer token |
| `./run.sh <scenario>[,<scenario>...]` | Runs one campaign in a container, with one or several scenarios, stopped after `workshop.timeout` (default 2 minutes). Prints a summary and the path of the HTML report at the end; the verdict is the exit code: 0 passed, 201 failed |
| `./gate.sh [scenario]` | The same verdict, built from source with Gradle, as a pipeline would. One or two minutes |
| `./gate-ci.sh` | Runs the GitHub workflow of this repository locally, with `act` in a container |
| `./logs.sh [service]` | Follows the logs |
| `./down.sh` | Stops the sandbox, keeps the data |
| `./reset.sh` | Stops it and deletes the data: empty topics, empty database, empty metrics |

Scenarios: `http-only`, `http-max`, `end-to-end`, `db-verification`, `dlq-watch`, `batch`, `ramp`.
What each one asserts is in [`scenarios/README.md`](scenarios/README.md).

## The checklist is the configuration

Every threshold lives in one file, [`gate.env`](gate.env):

```properties
workshop.rate=100
workshop.duration=60s
workshop.http.p99=200ms
workshop.e2e.p99=2s
workshop.kafka.max-lag=500
```

`./run.sh`, `./gate.sh` and the workflow all read it, so a line you change there changes the campaign, the
local gate and the pipeline job at once. For one run only, give the value on the command line:

```shell
./run.sh end-to-end workshop.e2e.p99=1s
```

That file is the paper worksheet [`worksheets/gate-checklist.md`](worksheets/gate-checklist.md), transcribed.
Fill the paper first: a threshold comes from a measurement on your laptop, never from a round number.

## The pipeline

[`.github/workflows/performance-gate.yml`](.github/workflows/performance-gate.yml) is the deliverable of
the workshop. It builds the scenario from source, runs it against the platform, fails the job when a
threshold is breached, and keeps the report as a job artifact.

`./gate-ci.sh` runs that same file on your laptop with `act`, against the sandbox you started — no account,
no cloud runner, and nothing to install: act and the runner both come as containers. The job joins the
network of the sandbox, so it calls the services by their names and no laptop address is involved. It
works in Git Bash too. Like a hosted runner, the job downloads the GitHub actions and Java 21: it needs
internet access.

On your own CI, the only thing to change is where the platform is: `WORKSHOP_HOST`, or the service
names of whatever your pipeline deploys to.

## The units

[`docs/UNITS.md`](docs/UNITS.md) lists every unit with its tag. `git checkout unit-2.3` puts the repository
in the state that unit starts from.

## If something goes wrong

| Symptom | Fix |
|---|---|
| `./up.sh` lists images to download | A pin moved since your pre-flight, or the pre-flight did not run. The listed images are downloaded once |
| `./up.sh` hangs on pulling | The images are large. Run the [pre-flight check](https://github.com/qalipsis/devopscon-munich-2026-pre-flight) first, on a better network |
| Port already in use | Stop what uses 1313, 8080, 8081, 8086, 8400, 9094, 5432, 16686 — or pair with your neighbour |
| `./gate.sh` says the network does not exist | Gradle runs in a container and joins the sandbox. Start it first: `./up.sh` |
| The scripts do not run on Windows | Use Git Bash or a WSL2 shell, from the folder of this repository. PowerShell does not run `.sh` files |
| `Permission denied` on a script | The scripts lost their permission to run (a ZIP download): `chmod +x *.sh scripts/*.sh` |
| The summary says that the consumer lag could not be read | The lag gate needs InfluxDB, and fails without it. `./logs.sh influxdb`, or `./reset.sh` and start again |
| A run warns that the persister still has orders to process | An earlier run left orders in Kafka. Wait until the consumer lag is 0 on the Chaos Mixer, then run again |
| The sandbox behaves oddly after a lot of chaos | `./reset.sh`, then `./up.sh`. It takes a minute |
| Docker is short of memory | Give Docker 5 GB. The stack fits in 4 |

## What is in here

```
up.sh down.sh reset.sh run.sh gate.sh gate-ci.sh logs.sh   the commands
gate.env                     the thresholds, in one file
wizard/                      the step-by-step pages (Hugo), served by ./up.sh on port 1313
workshop.env                 the settings of this workshop (tracking join URL)
deploy/                      the Compose stack of the platform (images pinned by digest) and QALIPSIS on top of it
scenarios/                   the QALIPSIS scenarios, as Kotlin source
.github/workflows/           the pipeline
worksheets/                  the two printed pages
docs/UNITS.md                the units and their tags
```

The wizard runs in Docker like everything else: the Hugo image is pulled by the pre-flight, nothing to
install. `./up.sh wizard` starts the wizard alone, without the sandbox. It sends anonymous progress to the
workshop tracker while the workshop is open; switch it off in its settings, or with
`WORKSHOP_TRACKING=off ./up.sh`. The pages and the theme are Apache-2.0, the
Outfit font is under the SIL Open Font License (`wizard/themes/workshop-wizard/static/fonts/OFL.txt`).

The platform sources are not here, on purpose: during the workshop the system under test is somebody
else's system, which is the situation you are in at home.

## Licences and terms of use

The content of this repository is licensed under the [Apache License 2.0](LICENSE).
Copyright 2026 QALIPSIS GmbH.

The images of the workshop platform (`workshop-platform-ingest`, `workshop-platform-persister`,
`workshop-platform-chaos-board`) are **not open source**: QALIPSIS GmbH lends them for this
workshop only. Their terms, and the licences of every image the workshop uses, are in the README of the
pre-flight repository: <https://github.com/qalipsis/devopscon-munich-2026-pre-flight#terms-of-the-workshop-images>.
