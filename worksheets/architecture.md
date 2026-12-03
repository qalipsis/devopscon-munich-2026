# Your own architecture

Ten minutes, your system, not the sandbox. Block 4 uses this page.

Name: ______________________________    System: ____________________

## 1. Draw the path of one request

From the client to the last thing that happens because of it. Include what happens *after* the
response is sent: queues, consumers, batch jobs, projections, exports.

```




```

## 2. Where does the answer leave before the work is done?

| Step that answers before the work is done | What waits behind it |
|---|---|
| | |
| | |
| | |

## 3. The blind spot

The step where a user-visible failure would **not** show up in your current dashboards or alerts:

____________________________________________________________________________________

What signal would have shown it? ____________________________________________________

Where is that signal today (metric, log, queue, database)? __________________________

## 4. One gate sentence

Fill this in, one line, ready to paste into a backlog item:

> The pipeline stage ____________________ fails when ____________________ (signal) is above
> ____________________ (threshold), measured by ____________________ (scenario), because
> ____________________ (what breaks for the user otherwise).
