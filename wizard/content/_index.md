---
title: Green API, lagging consumers
uid: welcome
pageKind: welcome
goal: The sandbox runs on this laptop, and you know how to use this wizard.
---

## What we build today

Today, a load test becomes a **gate**: a check that decides if a build may continue. Then the gate becomes a
**pipeline job that fails** when the system is not good enough. You do it on your laptop, not on slides,
against a real asynchronous system.

## The system under test

<figure class="system-chart">
<svg class="diagram" viewBox="0 0 896 464" role="img" aria-labelledby="diagram-title">
<title id="diagram-title">The system under test, the real system: POST /orders goes to the ingest-service, which writes to the Kafka topic orders and answers. The persister-service reads the topic and writes to PostgreSQL; failed orders go to the dead-letter topic orders.dlq. Outside it, QALIPSIS is one tool in both groups: it manipulates the system by sending the orders, and observes it by reading its results and records, plus some meters from InfluxDB. The Chaos Mixer also manipulates the system: it injects faults into both services. InfluxDB and Jaeger also observe it: InfluxDB collects its metrics, and Jaeger its traces.</title>
<defs>
<marker id="arrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="8" markerHeight="8" markerUnits="userSpaceOnUse" orient="auto"><path class="head" d="M0 0 L10 5 L0 10z"/></marker>
<marker id="arrow-tool" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="8" markerHeight="8" markerUnits="userSpaceOnUse" orient="auto"><path class="head-tool" d="M0 0 L10 5 L0 10z"/></marker>
</defs>
<rect class="system" x="214" y="108" width="672" height="224" rx="14"/>
<text class="zone" x="232" y="292">SYSTEM UNDER TEST</text>
<text class="note" x="232" y="312">the real system</text>
<g class="tool">
<rect x="10" y="28" width="100" height="408" rx="8"/>
<rect x="232" y="28" width="468" height="56" rx="8"/>
<rect x="232" y="380" width="180" height="56" rx="8"/>
<rect x="568" y="380" width="132" height="56" rx="8"/>
</g>
<g class="part">
<rect x="232" y="132" width="132" height="64" rx="8"/>
<rect x="400" y="132" width="132" height="64" rx="8"/>
<rect x="568" y="132" width="132" height="64" rx="8"/>
<rect x="736" y="132" width="132" height="64" rx="8"/>
<rect class="dead" x="568" y="244" width="132" height="64" rx="8"/>
</g>
<g class="flow" marker-end="url(#arrow)">
<path d="M364 164 H399"/><path d="M532 164 H567"/><path d="M700 164 H735"/><path d="M634 196 V243"/>
</g>
<g class="link" marker-end="url(#arrow-tool)">
<path d="M110 156 H231"/><path d="M298 84 V131"/><path d="M634 84 V131"/>
<path d="M214 276 H111"/><path d="M322 332 V379"/><path d="M634 332 V379"/><path d="M232 408 H111"/>
</g>
<g class="name">
<text x="60" y="224">QALIPSIS</text>
<text x="466" y="52">Chaos Mixer</text>
<text x="298" y="160">ingest-service</text>
<text x="466" y="160">Kafka</text>
<text x="634" y="160">persister-service</text>
<text x="802" y="160">PostgreSQL</text>
<text x="634" y="272">dead-letter topic</text>
<text x="322" y="404">InfluxDB</text>
<text x="634" y="404">Jaeger</text>
</g>
<g class="note" text-anchor="middle">
<text x="60" y="244">sends the load</text>
<text x="60" y="260">gives verdict</text>
<text x="466" y="72">breaks the services</text>
<text x="298" y="180">answers here</text>
<text x="466" y="180">topic orders</text>
<text x="634" y="180">work is done here</text>
<text x="802" y="180">database</text>
<text x="634" y="292">orders.dlq</text>
<text x="322" y="424">metrics, dashboards</text>
<text x="634" y="424">traces</text>
<text x="162" y="150">POST /orders</text>
<text x="162" y="270">results, records</text>
<text x="171" y="401">meters</text>
</g>
<g class="note">
<text x="304" y="101">faults</text>
<text x="640" y="101">faults</text>
<text x="328" y="361">metrics</text>
<text x="640" y="361">traces</text>
</g>
<g class="zone">
<text x="355" y="17">TOOLS THAT MANIPULATE IT</text>
<text x="355" y="456">TOOLS THAT OBSERVE IT</text>
</g>
</svg>
<figcaption>Solid boxes are the real system. Dashed boxes are tools: remove them, and orders still flow. QALIPSIS spans both groups: it sends the load, then reads Kafka, PostgreSQL and InfluxDB to give its verdict.</figcaption>
</figure>

The most important point for today: **the HTTP service answers as soon as Kafka has the record.** Another
service saves the order in PostgreSQL later. The HTTP answer does not tell you if this works.

## How to read a page

Every unit has the same sections, always in the same order:

| Section | What it tells you |
|---|---|
| **Goal** | What you know at the end of the unit |
| **Start** | The `git checkout` of the unit, and the state of the Chaos Mixer |
| **Do** | The steps: a command, or an action in a web interface |
| **Observe** | Where to look, and what you should see |
| **Record** | The measurements you type into the gate checklist |
| **Takeaway** | One sentence to keep |
| **Stuck?** | Solutions to common problems, and how to continue if you are behind |

The **Start** box of a unit checks out a tag named after it, such as `unit-2.4`. Several tags point to the same
code: they are only there for convenience, so you can start any unit with its own tag, without looking up the
tag of an earlier unit.

Copy a command with one click, or with the key <kbd>c</kbd>. The keys <kbd>←</kbd> and <kbd>→</kbd> open the
previous and the next page. At the end of a unit, click **Completed**, or **Bypass** if you skip the unit:
both open the next page. Your measurements and answers are kept only in this browser.

## The sandbox and its views

You start the sandbox once, with `./up.sh` in unit 1.1. It then keeps running for the whole workshop: you
do not need to run `./up.sh` again, not even after the `git checkout` of a new unit.

When a page names an InfluxDB view, such as *InfluxDB · Stage view*, it is a dashboard of InfluxDB: open
**Dashboards** in the menu on the left of InfluxDB, then the dashboard with that name.

## Pre-flight not run yet? Start it now

If you could not run the pre-flight at home, start it **now**, during the introduction. It downloads about
8 GB of images over the network of the room, so start as early as possible:

{{< cmd >}}
git clone https://github.com/qalipsis/devopscon-munich-2026-pre-flight.git
cd devopscon-munich-2026-pre-flight
./preflight.sh
{{< /cmd >}}

It asks before each step. Read its terms before you accept them. Then come back here.

## Before we start

- The pre-flight passed on this laptop: its summary says that your computer is ready. The summary is also at
  the end of `preflight.log`, in the pre-flight folder.
- Docker can use at least **5 GB** of memory (see the resource settings of Docker).
- Clone the workshop repository. Keep this wizard open in its own browser tab during the whole workshop:

{{< cmd >}}
git clone https://github.com/qalipsis/devopscon-munich-2026.git
cd devopscon-munich-2026
{{< /cmd >}}

Run all the commands of the wizard in this folder. On Windows, use Git Bash or WSL2.

## Your laptop cannot run the sandbox?

Work with your neighbour on their laptop. The checklist and the worksheet still work in your own browser.
