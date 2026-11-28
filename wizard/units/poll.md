## What to take home

{{< take-home >}}

- `.github/workflows/performance-gate.yml` and `gate.env` from this repository.
- Your gate sentence, your worksheet, your checklist and your `gate.env`: all in the file above.

## What to change for your own pipeline

Only `WORKSHOP_HOST` in the workflow, or the service names of the environment that your pipeline deploys to.
Nothing else in the workflow is specific to this laptop.

## Clean up

Stop the sandbox. This keeps its data:

{{< cmd >}}./down.sh{{< /cmd >}}

`./reset.sh` also deletes the data. The Docker images stay on your laptop until you run `docker image prune`.

## Questions

Before or after the workshop: [eric.jesse@qalipsis.com](mailto:eric.jesse@qalipsis.com).

- QALIPSIS documentation: <https://qalipsis.io/docs/user-documentation/latest/>
- The scenarios of today: `scenarios/` in this repository.

## A reward for staying until the end

Thank you for being here until the last minute. The build is green, the consumers are caught up: time for a
round of **200 OK**, our small maze game.

<p><a class="btn btn-primary" href="https://game.qalipsis.io/200-ok/?s=t8hd" target="_blank" rel="noopener">Play 200 OK</a></p>
