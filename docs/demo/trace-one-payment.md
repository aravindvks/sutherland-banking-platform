# Demo: trace one payment end to end

Banking Experience Centre, about 5 minutes. SBP-O11y design, step 6. Internal.

**The point to land:** when a customer says "my payment didn't arrive", the bank can see that one payment's
whole journey in one place, with every service, queue, workflow step and partner call it passed through and
how long each took, without asking four teams to search four log systems.

## Before the session

- The stack is up with observability (`make up`). Grafana opens at the address you will show.
- Run `make demo-trace` once beforehand to warm the services; the first payment after a restart is slow.
- Open three browser tabs: Grafana Explore, the Overview dashboard and the Journey SLOs dashboard.
- The data is synthetic. Say so on screen.

## Run it

```
make demo-trace                       # or: GRAFANA=https://grafana.<env> scripts/demo-trace-payment.sh
```

The script:

1. signs in as the demo customer, Priya, and pays Ravi £25.00;
2. finds that payment's single trace in Tempo by its correlation ID (`COR-PAY-…`);
3. prints the journey as a timeline: when each step started, how long it took, and which service ran it;
4. prints three links: the trace as a waterfall, the payment's logs and metrics, and the journey against its SLO.

## Talk track

| Show | Say |
| --- | --- |
| The timeline in the terminal | "This is one payment. It entered at the BFF, went through Kafka to the orchestrator, ran as a Temporal workflow, and was posted to the core banking system through its adapter. Every hop is here, with its timing." |
| The waterfall in Grafana (first link) | "The same trace, drawn. The long bar is the call to the core. If that partner were slow, this is where you would see it first." |
| A span's attributes | "Every step carries the bank, the market, the journey and the correlation ID. Card numbers and emails are removed before anything leaves the bank's environment." |
| Overview dashboard (second link) | "From the trace to the logs: the same correlation ID finds every log line for this payment, in every service." |
| Journey SLOs dashboard (third link) | "And from one payment to all of them: is the payment journey meeting its target, how much error budget is left, which partner is unhealthy, and how close each important business service is to its impact tolerance." |
| Close | "It is built on OpenTelemetry, so it runs on any cloud: the open-source stack, or AWS, Azure, Google Cloud or Oracle's own monitoring. We can run it for you as a managed service." |

## If something goes wrong

- **"No complete trace yet"**: Tempo needs a few seconds to index. Run it again.
- **Services not healthy**: `docker compose -f infra/compose/docker-compose.yml ps`; a cold start takes a few minutes.
- **No Grafana link opens**: check `GRAFANA` points at the Grafana the audience can see.

CI runs this demo on every change (the e2e job, bank-1-everything), so it is known to work on the current code.
