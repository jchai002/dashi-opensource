# OpenTelemetry tracing

Tracing is opt-in. Normal app/test boots do not load the SDK. No cloud account
is needed. This foundation covers Rails requests/controllers, Active Job
enqueue/execution, and outbound Net::HTTP calls. GeneratePostJob also has
workflow/stage spans described below. Booking tools share execution spans;
Node internals remain a future increment.

## Run locally

```sh
docker compose -f compose.telemetry.yml up -d
OTEL_ENABLED=true OTEL_EXPORTER_OTLP_ENDPOINT=http://127.0.0.1:4318 bin/dev
```

Open [Jaeger](http://localhost:16686) and choose service `dashi`. Make a request
or run an application job. Restart any separately running worker with the
same tracing environment to instrument it too. This endpoint assumes Rails
runs on the host; an app container needs a collector hostname reachable from
that container.

The Jaeger container listens only on loopback. Its default trace storage is
in memory: traces disappear when it restarts. This is a development viewer,
not a persistent production monitoring deployment.

```sh
docker compose -f compose.telemetry.yml down
```

## Configuration

`.env.example` lists the settings. `OTEL_ENABLED=true` enables the initializer;
omitting it or setting `OTEL_SDK_DISABLED=true` leaves tracing off. Standard
`OTEL_SERVICE_NAME`, `OTEL_RESOURCE_ATTRIBUTES`, exporter and sampler variables
are supported. Default service name is `dashi`, with the Rails environment
stored as `deployment.environment.name`. Set an explicit sampling ratio when
enabling tracing outside local development.

For console output without Jaeger:

```sh
OTEL_ENABLED=true OTEL_TRACES_EXPORTER=console bin/rails runner 'OpenTelemetry.tracer_provider.tracer("dashi.smoke").in_span("smoke") {}'
```

Requests/controllers, Active Job, and Net::HTTP have explicit instrumentation;
SQL statements, job arguments, request bodies, and arbitrary headers are not
enabled for capture by this setup. HTTP query content is redacted before
export, including query components in full URL attributes. Paths, hosts,
status codes, job class/ID and exception information can still appear.

Active Job uses parent-child propagation through its serialized payload,
which is compatible with Solid Queue's Active Job interface. Human approval
arrives as a later HTTP request and begins another trace; application-level
links between approval and drafting are not added yet. Node/Remotion processes
also need separate instrumentation and context propagation in a later step.

Normal process exit shuts down and flushes the SDK. A forced kill cannot guarantee
delivery. Database rollbacks do not roll back exported traces.

## Verification

```sh
PGHOST=127.0.0.1 PGUSER=$(id -un) bundle exec rspec spec/integration/opentelemetry_spec.rb
```

The specs boot isolated Rails processes, verify disabled/kill-switch behavior,
trace a health request, round-trip a job through JSON serialization outside
its original active span, and exercise real Net::HTTP against a local mock
server. They check parent context, outgoing trace headers, and absence of
synthetic query/header/body secrets. No external service or real AI calls.

Initial local OTLP verification exported a synthetic job/HTTP trace to Jaeger
and retrieved it through the viewer API. Smoke artifacts are in `tmp/otel/`.
The smoke job used the test adapter with a serialized payload; it did not
start a real Solid Queue worker or write business records.

## GeneratePostJob workflow trace

The first application path has a `generate_post` span with four child spans:
`generate_post.analyze`, `.strategy`, `.plan`, and `.render`. They join the
Active Job trace when tracing is enabled; with tracing disabled the API is
a no-op. Existing Ruby HTTP instrumentation supplies HTTP children for real
requests within these stages.

Workflow metadata includes post/business IDs, platform, content type, and
final post status. Shared model-call spans record responding model,
input/output tokens, and estimated cost cents. Analysis records requested/returned photo counts
and whether it was fully cached; planning records slide count. Prompts,
captions, photos, specs, and media URLs are not added as application attributes.

Non-analyzing jobs record `dashi.outcome=skipped`. Raised errors remain errors
and are re-raised. A renderer's false return marks its stage and workflow as
errors even without an exception. Incomplete analysis records a degraded
outcome; raw-photo/individual-slide rendering fallbacks record degraded
outcomes and events, even if the final post status is ready. Existing job
behavior and fallback policies are preserved.

Shared model-call spans are now implemented as described below. Ruby-to-Node
context propagation and Node/Lambda API spans remain future work. The render stage measures the
whole renderer call, not every internal rendering boundary.

Verified locally with a synthetic GeneratedPost and metadata-only source
attachment: real job orchestration and DB updates, mocked analyzer/strategy/
planner/video renderer, outer transaction rollback. Jaeger trace:
[synthetic workflow](http://localhost:16686/trace/51ea5b923804895e0a77b19b0e207138).
Artifacts: `tmp/otel/generate-post-smoke.json` and `generate-post-trace.json`.
No real Gemini, AWS, rendering, or publishing calls were made. All four stage
spans were retrieved from Jaeger and verified as children of the workflow.
The Ruby suite passed 993 examples, including success, false-return failure,
raised error, incomplete analysis, skipped jobs, and photo fallback signals.

## Shared model-call instrumentation

`Telemetry::Tracing.model_call` records one client span per actual request
attempt. Gemini's common Interactions boundary covers draft, JSON drafting,
and chat, including every tool-loop round and capacity fallback. Claude's
shared Messages boundary covers draft/chat and inherited JSON drafting.
Public wrappers and the tool loop do not add duplicate model-call spans.

Spans record requested/responding model, provider, operation, fallback flag,
duration, known token usage, estimated cost cents, and finish reason when
available. Failed attempts retain their own error span with error type and
HTTP status when available, then propagate the original adapter error.
Model spans do not copy prompts, output text, tool payloads, opaque thoughts,
API keys or raw error bodies. Existing parent workflow exception recording
is unchanged; it may contain underlying exception messages.

GeneratePostJob retains its business-stage spans and outcome signals but no
longer repeats model token/cost attributes on stages. Sum these attributes
only over model-call spans. Existing AIUsageLog/database accounting is
unchanged; traces additionally expose intermediate attempts. Failed requests
without returned usage have unknown usage/cost, not a fabricated zero.
MockProvider emits no real-request model span. Disabled SDK behavior stays
no-op. Shared tool-execution spans are described below.

Verification: 1,003 Ruby examples passed, including ten new model tracing
cases for successful calls, JSON mode, tool rounds, 503 fallback, terminal
API and transport errors, Claude request/response compatibility, no-op
tracing, parentage, and excluded content. All provider requests were mocked;
no new real model calls were made.

## Booking and shared tool traces

The customer drafting path now has this shape (each model round and tool call
is a separate span):

```text
brain.handle_inbound
├── booking.intent
│   └── chat <fast model>
└── ai.tool_loop
    ├── chat <reply model>
    ├── execute_tool manage_booking
    │   └── booking.contact.validate (when contact is supplied)
    ├── chat <reply model>
    └── ... final reply round
```

`AI::Provider#chat_with_tools` owns loop/tool instrumentation for every provider
and caller, including owner operations. No per-handler wrappers are needed.
The loop records round count and budget exhaustion. Tools record call ID,
name, round, argument field names, booking action, contact presence, bounded
result code, and outcome. Contact validation records accepted/rejected without
the contact value; it also runs during approval when existing persistence
validation calls it. Intent records detected/no-intent; malformed JSON records
a degraded event while preserving the existing nil fallback.

Conflicts, invalid contact/arguments, and missing bookings are handled outcomes,
not exception failures. Returned `Error:` results, raised exceptions, and round
budget exhaustion mark error spans. Tool arguments/results, customer names,
contacts, final replies, and raw exception messages are not added to these
application spans. Existing outer request/job instrumentation can still record
exceptions. A successful customer booking tool stages an action for approval;
it does **not** mean the booking has been committed. Human approval remains a
later trace. Owner tools retain their existing immediate-write behavior.

Verification: 1,016 Ruby examples passed, including 13 new tracing cases.
A synthetic local run used real Brain, Gemini adapters, availability checks,
and contact validation with mocked model HTTP. The first tool's KB-only phone
was rejected; the next call omitted contact and staged the booking. Four model
calls, two tools, and one validation span were exported and retrieved from
[Jaeger](http://localhost:16686/trace/f98e434160a3e5b8bdb107dc019261ae).
All synthetic database writes were rolled back; no external AI, notification,
or publishing calls were made. Local artifacts: `tmp/otel/booking-smoke.rb`,
`booking-smoke.json`, and `booking-trace.json`. The trace is in-memory and
disappears if Jaeger restarts.

## Rails errors and local AI evidence

`Rails.error` is the reporting entry point. `Telemetry::ErrorSubscriber` is
registered once at boot and writes structured Rails error logs even when the
tracing SDK is disabled. With an active span it adds an `exception` event:
exception class, up to 60 backtrace frames (file, line, method), handled flag,
and source. Logs include the same trace/span IDs and optional `APP_REVISION`.
Error messages, arbitrary Rails error context, and local variables are omitted
from this subscriber. Set `APP_REVISION` to the deployed commit SHA to match
line numbers to the right code; it also becomes OTel `service.version`.

The shared model/tool boundaries report raised failures before re-raising.
Customer and owner tool dispatchers report rescued exceptions before returning
their existing error strings. Expected conflicts and validation rejections
are not reported as exceptions. A recovered tool failure has a failed child
span while the enclosing agent loop can finish successfully. Rails suppresses
repeat reports of the same exception object. This does not instrument every
existing rescue elsewhere in the application.

Local evidence is separately opt-in:

```sh
OTEL_ENABLED=true AI_EVIDENCE_ENABLED=true bin/dev
bin/ai-evidence <trace-id>
```

`AI_EVIDENCE_DIR` defaults to `log/ai_evidence`. Each active trace has one JSONL
file containing workflow IDs/outcomes, each Gemini/Claude request's model input
and configuration, normalized model text/tool selections, tool arguments/results,
and reported exceptions. Every event includes timestamp, trace/span IDs and
revision. These records stay on disk; they are not sent to Jaeger. The read-only
CLI prints the records without booting Rails or contacting external services.
No evidence is written without valid trace context, with capture off, or with
the SDK kill switch. Sampling can omit the corresponding exported trace even
when local evidence exists. MockProvider has tool evidence but no real model
request evidence.

Filtering applies centrally to copies, preserving the original requests and
signed history. Rails parameter filters and explicit credential/signature keys
are removed; media data and thought blocks are omitted. Text filters mask
emails, phone-like numbers, URLs and recognized credential values/patterns,
including JSON-encoded payloads. Names and other business/customer prose can
remain: this is filtered diagnostic evidence, not anonymous data or an exact
replay fixture. Tool error text may remain after filtering even though the
exception subscriber omits its message. Capture excludes headers and opaque
provider response content. Arrays/strings and events are bounded; oversized
events contain a truncation marker instead of the payload.

New directories/files use permissions 0700/0600. Writes use a cross-process
file lock and preserve application behavior if evidence storage fails. Files
inactive for seven days are removed on writes or explicit cleanup. The default
100 MiB budget (`AI_EVIDENCE_MAX_BYTES`, minimum 128 KiB) evicts oldest files
when necessary and may leave incomplete histories. For expiry during idle
periods, schedule this command on the host that holds the evidence directory:

```sh
bin/rails runner 'Telemetry::Evidence.prune!'
```

Production now uses the existing persistent log volume and hourly cleanup, as
described below. Local development files survive process restart on the host.

Verified with an injected, process-local booking exception and mocked model
HTTP: [error trace with source line](http://localhost:16686/trace/5f3b787c6fe6863f8590e3d29df1694e).
Open `execute_tool manage_booking` → Logs/Events → `exception` to see
`tmp/otel/booking-error.rb:19`. The corresponding local evidence has 11 events;
all synthetic DB writes rolled back. Script and exported trace are under
`tmp/otel/booking-error*`; the live viewer trace disappears on Jaeger restart.
The full Ruby suite passed 1,029 examples, including isolated SDK-off error
reporting, both provider boundaries, owner/customer rescues, filtering,
unchanged requests, correlated evidence, retention/cap, and storage failure.

## Production deployment

Optional single-host deployment: review the setup script for your own server before running it.
Configure `DEPLOY_HOST` and `DEPLOY_USER` in your shell before using the SSH examples.

Production uses the same Rails instrumentation with a separate Jaeger 2.23.0
container (`dashi-jaeger`) on `dashi-observability`, plus filtered AI evidence
in the existing persistent `dashi_logs` volume. `APP_REVISION` identifies the
application commit; existing session/encryption/API secrets are preserved.

Jaeger uses [Badger](https://www.jaegertracing.io/docs/2.23/storage/badger/),
with a 168-hour span TTL and five-minute storage maintenance. Data survives
collector/container restarts. Its host path `/var/lib/dashi/traces` is an ext4
loop filesystem backed by `/var/lib/dashi/traces.img` (2 GiB maximum). The
`var-lib-dashi-traces.mount` systemd unit mounts it before Docker at boot.
The container runs as UID 1000 with a 512 MiB memory limit, 0.5 CPU limit,
bounded Docker logs and a Collector memory limiter. Self-tracing is disabled
using `OTEL_TRACES_SAMPLER=always_off` on Jaeger only; Rails sampling is separate.

At filesystem capacity the collector can reject/drop new spans; the cap is not
a rolling eviction mechanism. TTL makes expired spans unqueryable; physical
space reclamation happens through Badger maintenance/compaction. Do not delete
individual Badger files. Monitor storage usage and exporter failures before
capacity is reached. Export incident traces separately if they need preserving.
Rails export uses a bounded asynchronous queue and a two-second HTTP timeout;
collector failure does not intentionally fail the customer operation. Current
Rails sampling is 100% for the initial low-traffic rollout; measure volume
before reducing it (head sampling can miss failures).

Ports are private: UI/query is bound only to host loopback :16686; OTLP :4318
is reachable on the Docker network and has no host/public published port.
There is no public observability URL. Use SSH:

```sh
# Read machine-readable OTLP trace JSON (v3 API).
bin/prod-trace --services
bin/prod-trace <trace-id>

# Read local AI evidence on the production volume.
ssh "$DEPLOY_USER@$DEPLOY_HOST" 'docker exec dashi-web bin/ai-evidence <trace-id>'

# Optional viewer, using :16687 so local development Jaeger can keep :16686.
ssh -N -L 16687:127.0.0.1:16686 "$DEPLOY_USER@$DEPLOY_HOST"
# Open http://localhost:16687
```

`bin/setup-production-telemetry` runs **on the production host**. It creates
only the dedicated backing image if missing, installs/mounts the systemd unit,
validates config, and replaces the collector. It preserves existing trace
storage. It also permits the observability subnet in PostgreSQL for only the
`dashi` role and `dashi_production` database (SCRAM authentication). The setup script detects the Docker subnet; PostgreSQL must permit it before Rails switches networks.
`bin/deploy` preserves the remote `.env.production` by default, attaches
Rails to the observability network when tracing is enabled, stamps the revision,
runs migrations before stopping the old app, retains `dashi:previous`, and checks
HTTP health. Use `DEPLOY_UPLOAD_ENV=true` only when deliberately replacing the
server environment with the local file. The collector must be healthy before
an enabled Rails deployment cuts over.

AI evidence keeps its separate 100 MiB cap. Solid Queue runs
`Telemetry::Evidence.prune!` hourly at minute 27, including during idle periods.
Files inactive for seven days expire on that cleanup cadence; this is not a
strict per-event seven-day deadline. Evidence and traces are separate stores:
JSONL evidence is read through SSH, while Jaeger provides indexed trace lookup.
Shared infrastructure is in place; automatic trace IDs on every ordinary Rails
log line, cross-trace human-approval links, and Node instrumentation remain
future work. Error logs already include trace/span IDs. The old proposals for a
Collector file-exporter backend were not selected for this rollout.

