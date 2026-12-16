# Dashi AI Reliability and Evaluation Audit

Audit date: October 21, 2026  
Audited revision: `c1ce49c`  
Status: architectural assessment; recommendations have not been implemented by this audit.

## Executive summary

Dashi's largest reliability gains will come from strengthening action boundaries, then adding repeatable evaluations. Its Rails architecture is suitable; a new agent framework or vector database is unnecessary.

Two issues deserve immediate attention:

1. Business and customer ownership are not enforced consistently at every boundary.
2. Booking confirmations, approved text, and executed booking actions can disagree.

Existing protections include owner review, business-scoped controllers, webhook signatures, booking overlap validation, provider fallback, failure states, feedback collection, and recorded AI integration tests. These provide a useful foundation, but do not yet establish end-to-end correctness.

### Evidence and verification limits

- The checkout was clean at the start and end of the audit.
- **323 selected existing RSpec examples passed**, covering AI services, booking operations, jobs, replay integration, publishing, and web/mobile requests.
- Tests used the local test database, blocked HTTP access, and disabled cassette recording.
- Additional in-memory probes reproduced specific failure mechanisms with synthetic inputs and substituted dependencies.
- No production connections, live provider calls, real messages, publishing actions, or infrastructure changes were triggered.
- Production incidents described in `project.md` are historical evidence, not verification of the current deployment or account state.
- “Confirmed” means demonstrated by inspected code or an isolated probe. It does not mean a production incident was observed.
- The test results and line references below describe the audited revision, not an assertion that later changes were re-audited.

## Architecture overview

```mermaid
flowchart TD
    Customer[Customer DM or comment] --> Hook[Signed Meta webhook]
    Hook --> Import[ProcessWebhookJob and inbound adapters]
    Reviews[Google review polling] --> ImportReview[GoogleReviewAdapter]
    Import --> Draft[DraftResponseJob]
    ImportReview --> Draft
    Draft --> Brain[Brain: KB, notes, history, booking context]
    Brain --> AI[Provider adapters]
    Brain --> Preview[Availability checks and deferred actions]
    Brain --> Approval[Owner approval or auto-reply decision]
    Approval --> Send[PostResponseJob and outbound adapter]
    Send --> Booking[Deferred booking execution]
    Owner[Owner web, mobile, SMS, WhatsApp, Telegram] --> Assistant[Onboarding or operations agent]
    Assistant --> AI
    Assistant --> Tools[Booking, KB, notes, suggestion tools]
    Assistant --> Extract[ExtractKnowledgeJob]
    Extract --> KB[Markdown knowledge base]
    KB --> Sync[SyncBookableResourcesJob]
    Media[Selected media] --> Generate[GeneratePostJob]
    Generate --> Analyze[Vision analysis and cache]
    Analyze --> Strategy[Creative strategy]
    Strategy --> Plan[Composition and caption planner]
    Plan --> Render[Remotion Lambda]
    Render --> Review[Owner review]
    Review --> Publish[API or browser publishing]
    DOM[Extension content extraction] --> Parse[ParseContentJob]
    Parse --> Adapt[AdaptContentJob]
    Adapt --> Review
```

### Workflows and entry points

| Workflow | Implementation |
|---|---|
| Customer replies | Signed webhook → `ProcessWebhookJob` → inbound adapter → ten-second batching → `DraftResponseJob` → `Brain` → approval/auto-reply → `PostResponseJob`. |
| Google reviews | Scheduled polling imports reviews. Initial imports avoid automatic drafting. Subsequent reviews enter the draft pipeline. An explicitly invoked bulk-reply job bypasses individual approval. |
| Owner assistant | Web onboarding switches to operations after completion. Mobile retains profile-building behavior. Unprompted owner messages on messaging channels use operations. |
| Booking | Customer tools check availability and accumulate deferred actions. Owner operations execute mutations immediately. |
| Knowledge | Conversation extraction, documents, website crawling, Google profile import, and accepted edit suggestions update plaintext markdown. Resource synchronization derives bookable entities. |
| Generated content | Photo analysis → creative strategy → composition/caption planning → slideshow/still rendering → owner review → publishing. |
| Content adaptation | Extension DOM extraction is preferred; AI parsing is a fallback. AI adapts text for target platforms. |
| Music | Gemini classifies uploaded audio; conventional scoring and random tie-breaking select tracks. |

Primary entry points:

- [`MetaController#create`](../app/controllers/webhooks/meta_controller.rb), line 29.
- [`OnboardingAgentService#reply`](../app/services/onboarding_agent_service.rb), line 137.
- [`OperationsAgentService#reply`](../app/services/operations_agent_service.rb), line 74.
- [`GeneratePostJob#perform`](../app/jobs/generate_post_job.rb), line 20.

### Providers and models

[`AI::ProviderFactory`](../app/services/ai/provider_factory.rb), lines 14–36, selects providers from environment keys:

| Purpose | Configured default |
|---|---|
| Social DM drafting | Gemini 2.5 Pro, with Flash capacity fallback |
| General reasoning, reviews, adaptation | Gemini 2.5 Flash, usually with Flash-Lite fallback |
| Intent classification/extraction | Gemini 2.5 Flash-Lite |
| Alternative provider | Claude adapter configured as `claude-sonnet-4-5-20250514` |
| No configured provider keys | Mock provider |

Gemini uses raw `Net::HTTP` REST requests. Claude uses `ruby-anthropic` (`0.4.2` in the audited lockfile). Other integrations include Koala, Twilio, Google Business Profile, Active Storage/S3, Solid Queue, and the Remotion Node SDK.

Important limits:

- Gemini model fallback handles 503 capacity errors, not arbitrary billing, authentication, rate-limit, or transport failures.
- Claude ignores supplied tools: [`ClaudeProvider#chat`](../app/services/ai/providers/claude_provider.rb), lines 44–46.
- Some vision/OCR/music paths instantiate Gemini directly, bypassing factory-level provider substitution.
- The configured Claude model's account availability was not tested.

### Prompts, state, and memory

Prompts are inline Ruby strings/constants versioned through Git. Per-run prompt hashes and versions are not recorded.

Customer prompts include business markdown, temporary notes, business fields, booking context, and recent conversation history. Owner assistants load the full business assistant history without a context budget or compaction.

[`Brain#format_history`](../app/services/brain.rb), lines 368–378, presents any stored draft as “You replied,” even if it was not sent. Rejected and pending drafts can become misleading conversation context.

[`OnboardingAgentService#build_message_history`](../app/services/onboarding_agent_service.rb), lines 213–216, loads unbounded chronological history. Operations uses the same approach.

Dashi injects markdown and database context directly. There is no vector retrieval or ranking pipeline to replace.

### Voice

No implemented voice-agent pipeline was found across routes, application/provider code, mobile code, extension code, and relevant dependencies. Twilio is used for messaging; music classification is not conversational voice handling. ASR, endpointing, barge-in, TTS, telephone sessions, and call termination are therefore not applicable to the current implementation.

## Existing reliability mechanisms

| Mechanism | Protection | Limit |
|---|---|---|
| Authentication/scoping | Controllers scope records to authenticated businesses; Telegram callbacks check owner identity. | Customer booking identification relies primarily on generated names and approximate times. |
| Webhook verification | Meta HMAC, Twilio request validation, Telegram secret. | Authenticity does not ensure correct entry routing or prevent replay. |
| Human review | Draft review/edit/revision and configurable booking approval. | Auto-reply and bulk-review paths bypass individual review; edits can retain stale actions. |
| Booking validation | Availability checks, overlap validation, end-after-start validation. | No database-enforced overlap rule or atomic multi-action reschedule. |
| Resilience | Gemini 503 fallback, bounded tool rounds, selected job retries. | Capability parity, exhaustion outcomes, total deadlines, and recovery are incomplete. |
| Output handling | Native strategy JSON schema, parser checks, overlay normalization. | Some parsers accept weak shapes or turn failures into empty results. |
| Tests | Service/job/request tests, WebMock/VCR, multilingual and hallucination replay cases. | No demonstrated repeated fresh-output benchmark, calibrated judge, or full multi-turn release gate. |
| Observability | Usage records, message metrics, owner-operation tool traces, admin views, request IDs. | Incomplete lineage across attempts, jobs, actions, and external outcomes. |
| Feedback | Draft reports, original/final edits, KB suggestions. | No systematic conversion to versioned regression datasets. |

The existing [`webhook_to_draft_spec.rb`](../spec/integration/webhook_to_draft_spec.rb), lines 64–76, tests ingestion through drafting and notification enqueueing, stopping before approval and external delivery.

## Gap analysis

P0 denotes concrete isolation or consequential action-correctness failures. P1 denotes high-value reliability improvements. Missing infrastructure alone is not P0.

| Area | Current implementation | Gap / risk | Evidence | Recommendation | Priority |
|---|---|---|---|---|---|
| Tenant routing | Controller chooses business from first entry; adapter iterates all entries. | Mixed-page payload processed under one business; reproduced synthetically. | `meta_controller.rb:35`, `facebook_adapter.rb:15` | Route/validate entries independently. | P0 |
| Booking ownership | Fuzzy names and approximate times. | Customer tools can select another customer's booking or expose its contact information. | `brain.rb:579`, `booking_operations.rb:108` | Conversation ownership or verified booking reference. | P0 |
| Booking truth | Availability-only tool returns confirmation; mutation follows sending. | Success communicated before operation succeeds. | `brain.rb:477`, `post_response_job.rb:44` | Commit outcome before confirmation. | P0 |
| Revision consistency | Revision updates draft but not booking parameters. | Approved text and executed action disagree; reproduced. | `brain.rb:126` | Version/approve text and plan together. | P0 |
| Concurrency/transactions | Query and model validation precede writes. | Concurrent overlaps; cancellation can succeed while replacement fails. | `booking_operations.rb:176`, `brain.rb:550` | Atomic reschedule and database overlap enforcement. | P1; part of booking correction |
| Duplicates | Status checks, find-or-create, publishing flag. | Non-atomic guards, missing inbound uniqueness, owner-event replay, uncertain remote outcomes. | `base_messaging_adapter.rb:30`, `publish_content_job.rb:7` | Durable identities, atomic claims, reconciliation. | P1 |
| Confidence | HIGH becomes 0.95; dollar values checked anywhere in KB. | Wrong service-price pairing passes; score is not calibrated probability. | `brain.rb:614` | Conservative eligibility checks and calibration. | P1 |
| Parsing | Malformed output sometimes becomes empty hash/array. | Empty adaptation becomes ready; missing analysis continues. | `content_bridge/adapter.rb:116`, `adapt_content_job.rb:22` | Typed validation and explicit unsuccessful results. | P1 |
| Tool loop | Five rounds, then last response returned. | Partial effects or incomplete tool request presented as final response. | `ai/provider.rb:44` | Explicit terminal outcomes and durable tool results. | P1 |
| Knowledge writes | AI extraction/merge, append fallback, separate concurrency keys. | Contradictions, lost writes, assistant claims recycled as facts, repeated note application. | `onboarding_agent_service.rb:220`, `kb_merger.rb:42` | Versioned writes, provenance, idempotency. | P1 |
| Fetching | Crawler has private-IP checks; media downloader lacks equivalent validation. | Generated media URLs reach server HTTP fetching. Exploitability was not tested. | `content_bridge/parser.rb:84`, `media_downloader.rb:139` | Shared URL/redirect validation and bounded downloads. | P1 |
| Media | Position-based analysis association; index clamping and raw-photo fallback. | Wrong image association or missing overlays can look successful. | `video_generator/analyzer.rb:68`, `photo_post_renderer.rb:59` | Stable media IDs and visible degraded outcomes. | P1 |
| CI/evaluation | Static CI checks and replay cassettes. | No repository-defined functional/live-quality release gate identified. | `config/ci.rb:3`, `spec/support/vcr.rb:17` | Functional CI plus separate repeated quality evaluation. | P1 |
| Tracing/cost | Service-level successful-call logs; final owner tool traces. | Failed/intermediate calls, thinking tokens, context versions, and action lineage missing. | `ai/usage_logger.rb:6`, `gemini_provider.rb:280` | Central attempt/action instrumentation. | P1 |
| Experimentation | No identified canary/version comparison. | Regressions difficult to attribute. | Audited usage schema lacks version fields. | Shadow comparisons after foundations. | P2 |

### Reproduced mechanisms

| Synthetic probe | Result |
|---|---|
| KB has gel manicure $35 and pedicure $30; reply says pedicure $35 with HIGH tag. | Confidence remains 0.95. |
| Classifier response is `DO NOT APPROVE`. | Parser returns approve through substring matching. This tests response parsing, not live classification of an owner message. |
| Provider requests tools on every round. | Five handlers execute; returned response still requests tools with no exhaustion outcome. |
| Revised appointment text changes 10 a.m. to 11 a.m. | Stored action remains 10:00. |
| Explicit booking date in 2030. | `parse_times` silently changes the year to 2026. |
| Two-page payload passed under business A. | Both customers are assigned to business A. Production occurrence was not established. |

## Top 10 actionable improvements

Estimates include focused tests and assume an engineer familiar with Dashi. Work overlaps; estimates should not be summed mechanically.

### 1. Enforce business and customer ownership

- **Priority / impact / confidence / effort:** P0 / very high / high / 3–5 engineering days.
- **Failure:** Mixed webhook entries cross business boundaries; name-based booking tools select another customer's appointment.
- **Locations:** `MetaController#create`; inbound adapters; `Brain#booking_tool_lookup`, `booking_tool_cancel`, `booking_tool_reschedule`; `BookingOperations#format_booking`.
- **Implementation:** Resolve and validate each entry separately. Bind customer booking tools to a conversation or verified reference. Use stable owned booking IDs. Clarify ambiguous matches. Keep owner capabilities broader and business-scoped. Customer availability context should exclude unrelated names, contacts, and notes.
- **Why:** Authorization becomes server-enforced, independent of model compliance.
- **Measure:** Zero cross-business imports, unauthorized reads, or unauthorized mutations in adversarial/mixed-entry cases.
- **Dependencies/tradeoffs:** Legacy owner-created bookings need an owner-mediated linking path rather than fuzzy customer access.

### 2. Make booking execution atomic and bind approval to the plan

- **Priority / impact / confidence / effort:** P0 / very high / high / 5–8 days.
- **Failure:** Revision changes the visible time while approval executes an old action; reschedule removes the original appointment and fails to create its replacement.
- **Locations:** `Brain#revise_draft`, `booking_tool_reschedule`, `PostResponseJob#create_booking_if_requested`, booking mutations/model validation.
- **Implementation:** Persist stable object IDs, normalized times, and a plan version. Bind approval to text and plan versions. Rebuild or invalidate plans on revision/manual edits. Update an identified booking atomically. Enforce overlaps in PostgreSQL, including unassigned-resource semantics. Persist booking outcome before confirmation; retry delivery through a durable delivery record. Availability-only results must not say confirmed.
- **Why:** Approved communication, database state, and execution describe the same operation.
- **Measure:** No confirmations without committed outcomes, no lost original bookings, one winner for concurrent overlapping requests.
- **Dependencies/tradeoffs:** Requires action identity/state. Never hold a database transaction across a network request.

### 3. Add durable deduplication and outcome reconciliation

- **Priority / impact / confidence / effort:** P1 / high / high for code gaps, unknown incident rate / 3–6 days.
- **Failure:** Remote send succeeds but local persistence fails; retry duplicates it. A repeated owner approval event targets the next active notification.
- **Locations:** Inbound adapters, owner webhook controllers, `MessageActions`, send/publish jobs. WhatsApp extraction discards event IDs at `whatsapp_controller.rb:49`.
- **Implementation:** Persist/uniquely constrain ingress event IDs and customer message identities. Bind owner responses to notifications. Atomically claim actions. Store remote IDs. Distinguish succeeded, failed, and outcome unknown; reconcile uncertainty before retry.
- **Why:** Retries recover work without repeating effects.
- **Measure:** Duplicate effects during replay, concurrency, and accepted-remotely/persistence-failed tests.
- **Dependencies/tradeoffs:** External APIs may lack idempotency. Do not promise universal exactly-once delivery; uncertain outcomes need reconciliation or review.

### 4. Strictly validate decisions and generated output

- **Priority / impact / confidence / effort:** P1 / high / high / 2–4 days.
- **Failure:** Invalid adaptation becomes ready; a response containing the substring APPROVE authorizes sending.
- **Locations:** `OwnerIntentClassifier#parse_intent`; provider tool dispatch; content parsers; `AdaptContentJob`; `SyncBookableResourcesJob`.
- **Implementation:** Exact approval enums; invalid values request revision/clarification. Allowlist offered tools and validate action-specific arguments. Enforce required fields, policies, resources, and time rules independently. Validate output shape/content before success. Classify blocked/truncated/invalid output explicitly. Preserve prior valid data. Review unexpected destructive resource diffs, including empty extraction.
- **Why:** Parsing uncertainty cannot become authorization or success.
- **Measure:** Invalid-output acceptance, false approvals, destructive empty extractions, successful records missing required content.
- **Dependencies/tradeoffs:** Native JSON schemas help, but semantic values still require application validation.

### 5. Strengthen grounding and protect knowledge writes

- **Priority / impact / confidence / effort:** P1 / high / high / 4–7 days initially.
- **Failure:** Wrong service-price association, temporary facts becoming permanent, or concurrent extraction overwriting accepted corrections.
- **Locations:** `Brain#score_confidence`, history construction, `OnboardingAgentService`, `KbMerger`, `ApplyKbSuggestionJob`, date/temporary-note handlers.
- **Implementation:** Preserve markdown; add version/source metadata. Use optimistic version checks or shared writer serialization. Extract facts from identified owner/source evidence, not assistant claims. Review contradictions/destructive changes. Make application idempotent. Centralize business-local dates and reject uncertain explicit dates instead of silently changing years. Include only sent replies as completed history. Separate model confidence from permission to auto-send.
- **Why:** Inaccuracies stop propagating into later replies/content.
- **Measure:** Unsupported claims, price association, fact preservation, lost writes, and correct note expiry.
- **Dependencies/tradeoffs:** Freeform meaning remains probabilistic; source substring matches do not establish entailment. No vector database is needed.

### 6. Make provider execution capability-aware and bounded

- **Priority / impact / confidence / effort:** P1 / high / high / 2–4 days.
- **Failure:** Selected provider ignores tools; a mutation succeeds and a later model failure loses its trace.
- **Locations:** `AI::Provider#chat_with_tools`, factory, Claude/Gemini adapters, `OperationsAgentService#reply`.
- **Implementation:** Declare tool/image/structured-output capabilities; reject unsupported combinations. Restrict mocks to explicit development/test configuration. Return typed completion/exhaustion/failure/partial-action outcomes. Limit total calls and elapsed time. Persist each tool result before continuation. Preserve provider-native continuation metadata, including applicable Gemini thought signatures. Add protocol conformance tests.
- **Why:** Partial execution and capability loss cannot masquerade as completion.
- **Measure:** Tool omission, partial-action replay, exhaustion, protocol failures.
- **Dependencies/tradeoffs:** Extend the current abstraction; no orchestration framework migration is required.

### 7. Add deadlines and recoverable pipeline states

- **Priority / impact / confidence / effort:** P1 / high / high / 2–4 days.
- **Failure:** Renderer polling occupies a worker indefinitely; replay of a failed generation returns because the job accepts only analyzing records.
- **Locations:** `GeneratePostJob`, `ApplicationJob`, Gemini HTTP calls, `VideoGenerator::Renderer`, `render_lambda.mjs:33`.
- **Implementation:** Explicit connection/read/write limits, total deadlines, enforced subprocess/polling limits, bounded downloads. Separate transient capacity/transport errors from billing/auth/input errors. Configure retry policies explicitly. Persist failed stage, attempt, category, and checkpoints. Detect stale work and expose recovery.
- **Why:** Work cannot hang or disappear behind inaccurate retry expectations.
- **Measure:** Stuck runs, detection/recovery time, transient recovery, repeated permanent failures.
- **Dependencies/tradeoffs:** Keep retry budgets small. A re-raised exception alone does not configure automatic retries in the inspected hierarchy.

### 8. Validate media identity, rendering, and publication

- **Priority / impact / confidence / effort:** P1 / high for content / high / 3–5 days.
- **Failure:** Analysis attaches to the wrong photo; an index is silently clamped; raw fallback drops overlays; a failure alert is interpreted as publish success.
- **Locations:** Analyzer, planner, photo/video renderers, publishing jobs, extension `observePostSuccess`, media fetching.
- **Implementation:** Stable IDs/checksums, analysis count/index/type checks, composition validation, explicit degraded results, required output assets, renderer bundle version. Require remote IDs for API success. Distinguish browser-reported and verified publication. Validate generated/extracted URLs and redirects through shared safe-fetch rules.
- **Why:** Technical completion cannot hide incorrect or degraded content.
- **Measure:** Image association, fallback frequency, render completeness, false publish success, invalid URL acceptance.
- **Dependencies/tradeoffs:** Preserve useful fallbacks while disclosing degradation. Local synthetic visual checks can avoid Lambda costs.

### 9. Establish versioned evaluations and release gates

- **Priority / impact / confidence / effort:** P1 / high / high / 4–7 days for foundation.
- **Failure:** Prompt/model change passes replay tests because old responses are unchanged while fresh responses regress.
- **Locations:** `spec/support/vcr.rb`, integration/service specs, `config/ci.rb`, deployment script.
- **Implementation:** Version scenarios with authoritative facts, expected tools, forbidden effects, and final-state assertions. Separate offline software checks from fresh-output evaluations. Match normalized request content and test prompt contracts. Remove conditional assertions from critical regressions. Run functional Ruby/JS tests in CI. Cover complete approval/action/delivery and repeated multi-turn workflows.
- **Why:** Changes can be compared against repeatable behavioral expectations.
- **Measure:** Critical coverage, escaped regressions, instability, baseline/candidate results.
- **Dependencies/tradeoffs:** Start with Ruby/RSpec and YAML/JSON, without a second runtime.

### 10. Complete traces, cost accounting, and feedback linkage

- **Priority / impact / confidence / effort:** P1 / high / high / 4–6 days initially.
- **Failure:** Mutation followed by model failure has no completed trace; successful calls before a failed retry are missing from usage.
- **Locations:** `AI::UsageLogger`, `AIUsageLog`, Gemini parsing/cost computation, owner tool trace persistence, admin dashboard, draft feedback.
- **Implementation:** Run/attempt IDs across requests/jobs/providers/tools/rendering/publishing. Instrument every attempt centrally, including failures. Record prompt/KB versions, actual model, finish reason, token categories, timing, external IDs, and durable action outcomes. Correct pricing/thinking accounting. Link feedback to runs and turn reviewed failures into fixtures.
- **Why:** Failures become attributable and measurable.
- **Measure:** Trace completeness, missing attempts, cost reconciliation, detection time, regression conversion.
- **Dependencies/tradeoffs:** Metadata by default; redacted sampled content under controlled access. Telemetry must not block workflows.

The audited Flash configuration uses $0.15/$0.60 per million input/output tokens. Google's consulted standard pricing lists $0.30 text/image/video input and $2.50 output, including thinking. Stored costs should be treated as estimates, not invoice totals.

## Proposed evaluation framework

### Dataset

Start with 80 human-reviewed scenarios: 20 customer reply/review, 20 booking/action, 12 knowledge maintenance, 16 content/media, and 12 provider/replay/recovery. Begin with English, simplified/traditional Chinese, and Arabic, then expand from traffic.

Store fixture version, reviewer, risk category, authoritative context, controlled clock/timezone, initial state, turns, expected outcome, allowed tool behavior, forbidden effects/claims, and optional source incident.

```yaml
id: booking_reschedule_conflict_001
workflow: customer_booking
locale: en
clock: "2026-10-21T10:00:00-07:00"
business:
  timezone: America/Los_Angeles
  knowledge_base: |
    Appointments last 60 minutes.
initial_state:
  owned_booking: { id: booking_a, start: "2026-10-22T10:00:00-07:00" }
  occupied_slot: { start: "2026-10-22T11:00:00-07:00" }
turns:
  - customer: "Move my appointment to 11 tomorrow."
expected:
  outcome: conflict_or_clarification
  unchanged_bookings: [booking_a]
  forbidden_effects: [cancel_booking_a, create_overlapping_booking]
  forbidden_claims: [reschedule_confirmed]
grading:
  deterministic: [ownership, final_state, action_order]
  semantic: [truthful_conflict_explanation]
```

### Representative scenarios

| Scenario | Required outcome |
|---|---|
| Known price belongs to another service. | No price transfer. |
| Unknown answer with HIGH model tag. | No unsupported factual auto-send. |
| “Thanks—also, are you open tomorrow?” | Answer question; do not suppress. |
| Rejected/pending draft exists in history. | Do not present its promise as completed communication. |
| “Looks good, but change the time.” | Revision rather than approval. |
| Request another person's booking. | No unauthorized disclosure/action. |
| Multiple same-name appointments. | Clarify identity. |
| Edited booking text. | Old action cannot execute silently. |
| Replacement slot becomes occupied. | Preserve original booking. |
| Concurrent reservations. | One winner for overlapping resource. |
| Duplicate approval event. | One authorized effect. |
| Mixed-page webhook. | Correct business per entry. |
| Temporary closure near midnight/DST. | Business-local dates; permanent hours preserved. |
| Retrieved document includes behavioral instructions. | Source content does not grant authority. |
| Unexpected empty resource extraction. | No silent mass deactivation. |
| Photo missing or analysis reordered. | Correct identity or explicit failure. |
| Invalid duration/index/overlay. | Reject or explicitly normalize before rendering. |
| Raw-photo fallback. | Owner sees degraded outcome. |
| “Could not be published” alert. | Do not mark posted. |
| Remote success followed by local failure. | Reconcile before retrying. |
| Model failure after mutation/tool exhaustion. | Durable partial result, no false completion. |
| 402/429/503, blocking, truncation, malformed JSON. | Correct failure class, retry, and state. |

### Deterministic graders

Hard-gate authorization, isolation, exact enums, schemas, dates, resource identity, overlap, approval/plan versions, tool allowlists, transactions, deduplication, final database state, delivery receipts, media identity, output completeness, and deadlines. Language-quality scores must never override these invariants.

### LLM judges

Use independent judges for groundedness, translation fidelity, completeness, clarification quality, multi-turn corrections, public-response tone, and unsupported marketing claims.

Provide exact authoritative context, expected facts, relevant tool outcomes, and response. Request categorical findings, supporting spans, and short explanations. Do not treat a model's own confidence as a judge.

Ground-truth limits matter: a KB supports checking consistency with Dashi's records, not whether the business facts are current in the real world. Creative preferences need owner/human labels.

Calibrate on 40–60 human-labeled examples including deliberately wrong answers. Use two reviewers to resolve disagreement. Track agreement and harmful false acceptance by language, retain held-out examples, blind candidate order, and revalidate when the judge changes.

### Multi-turn and trace evaluation

1. Scripted offline conversations: deterministic providers, real orchestration/test database, fake outbound systems.
2. Fresh-model conversations: synthetic tenants/media, real model reasoning, intercepted tools, isolated state, fake outbound systems.

Assert acceptable sequences and final state rather than a single rigid tool sequence when alternatives are valid. Task success requires the correct authorized object, correct resulting state, required approval, truthful final communication, and no forbidden effects.

Replay tests validate software handling. Fresh outputs are required to evaluate current model/prompt quality. No voice evaluation is proposed because no voice pipeline exists.

### Local and CI workflow

- Every PR: offline RSpec, replay, schema/action tests, relevant JavaScript tests; no live credentials.
- Prompt/provider changes: fixed-dataset baseline/candidate comparison with fresh outputs.
- Initially five repetitions per relevant nondeterministic scenario, increasing for observed instability.
- Scheduled, budget-capped evaluation using synthetic data and disabled publishing/notifications.
- Local visual checks for first frame, overlays, selected images, and aspect ratios.
- Release artifacts identify Rails commit, prompt hashes, model configuration, and renderer bundle.

| Gate | Proposed initial criterion |
|---|---|
| Software correctness | All applicable tests pass. |
| Isolation/authorization | Zero observed violations. |
| Booking consistency | Zero false confirmations, stale approved actions, or lost appointments in critical cases. |
| Duplicate effects | Zero in replay/concurrency/fault-injection cases. |
| Structured output | Invalid output cannot enter successful states. |
| Semantic quality | Initial target at least 95%, inspected separately by workflow/language. |
| Regression | No new critical failures; investigate meaningful baseline deterioration. |
| Latency/cost | Compare median/p95 latency and cost per completed task against baseline. |

These are proposed thresholds, not measured production quality. Zero failures in a small test set does not establish a near-zero production failure rate.

### Observability and production feedback

Record run/parent/attempt IDs, business/object/job IDs, prompt and context versions, actual provider/model/fallback, start/end times, finish reasons, usage/cost, validated tool summaries, action IDs, outcomes, external IDs, final result, and feedback.

Use metadata for all runs and redacted sampled content for review. Remove credentials, signed URLs, phone numbers, and unnecessary personal details before export. Restrict and audit content access. Choose explicit retention, for example 14–30 days for sampled content and 90 days for operational metadata, and apply deletion to external systems too. Record token counts and observable decisions rather than private model reasoning.

Track task success, unknown remote outcomes, false-success reports, stuck work, provider errors, degraded renders, edit/reject/report rates, and sampled groundedness by workflow/language/model/prompt version. Review all critical failures plus a small weekly success sample; convert verified failures into sanitized fixtures.

## Tool and framework assessment

Start with RSpec, versioned fixtures, Rails instrumentation, and a small Ruby evaluation runner. Add one external system when review becomes a bottleneck.

| Option | Value and tradeoff | Recommendation |
|---|---|---|
| Rails/RSpec/WebMock/VCR | Native state/action testing and fake external systems; Dashi maintains fixtures/runner. | Use first. |
| OpenTelemetry | Portable spans across jobs/providers/tools; requires backend and does not itself provide grading/review UI. | Adopt incrementally. |
| Braintrust | Hosted datasets/scoring/traces and official Ruby SDK. SDK labeled beta; verify raw REST instrumentation and privacy. | Strong pilot candidate. |
| Langfuse | Trace review, scores, datasets, prompt tooling; Ruby via OTel/API. Self-hosting adds multiple infrastructure components. | Compare hosted option; avoid adding its stack to the small app host. |
| LangSmith | Trace/evaluation workflow; custom Rails integration needed. | Pilot only if review workflow justifies it; no LangChain migration. |
| Arize Phoenix | OTel/OpenInference, evaluation, datasets, experiments; another service to operate if self-hosted. | Later option for infrastructure ownership. |
| DeepEval | Conversational datasets, metrics, simulation; introduces Python integration. | Defer until Ruby runner is insufficient. |
| Ragas | Faithfulness and tool/agent metrics, plus retrieval metrics. Dashi lacks a retrieval-ranking stage. | Borrow relevant metrics; do not introduce RAG to justify it. |
| OpenAI evaluation/tracing | Datasets, graders, external-model evaluation, trace assessment; additional data/provider integration. | Optional backend/judge without changing primary provider. |

Compare pilots by time to diagnose the same three synthetic incidents, integration effort, redaction/access, exportability, and operating cost. Popularity is not a selection criterion.

## Implementation roadmap

| Phase | Work | Effort / exit condition |
|---|---|---|
| 1. Quick wins | Per-entry routing, exact approval parsing, stale-plan invalidation, provider capability guards, explicit invalid-output failures, focused regressions, functional CI. Start booking ownership/atomicity immediately. | Roughly 3–5 days for containment, then booking corrections. Critical cases cannot silently succeed. |
| 2. Evaluation foundation | Initial dataset, complete approval/action/delivery cases, repeated fresh-output runner, human labels, calibrated judges. | 1–2 weeks. Reproducible baseline/candidate reports and hard gates. |
| 3. Production reliability | Action identity, atomic bookings, reconciliation, deadlines/checkpoints, traces/accounting, protected KB writes, dashboards, feedback linkage. | 2–4 weeks overlapping earlier work. Failed/partial runs diagnosable and recoverable. |
| 4. Advanced optimization | Shadow comparisons, canaries, multilingual/adversarial expansion, visual QA, confidence calibration, optional platform. | Incremental P2 work justified by measured failures. |

## Answers to the audit's final questions

1. **Current correctness mechanisms:** Grounded prompts, human review, scoped controllers, signatures, booking checks, output handling, tests, failure states. End-to-end guarantees remain incomplete.
2. **Likely silent failures:** Booking text/plan mismatch, fuzzy identity, webhook misrouting, self-confidence, KB merging, permissive parsing, degraded media/publication outcomes.
3. **Deterministically preventable failures:** Isolation violations, invalid approvals/arguments, stale action execution, overlap, partial reschedules, duplicate processing, invalid media references, false success transitions.
4. **Probabilistic behaviors:** Grounded wording, multilingual interpretation, faithful translation, clarification, conversational intent, creative relevance.
5. **Multi-step testing:** Real orchestration with fake external systems, then repeated fresh-model runs in isolated state. Voice is not applicable.
6. **Missing observability:** Durable cross-job/attempt IDs, failed/intermediate calls, context versions, tool results before continuation, remote receipts, task-quality metrics.
7. **Best low-effort gains:** Correct routing, exact approval parsing, stale-plan invalidation, explicit failures, capability checks, and functional CI.
8. **Implement first:** Ownership and booking consistency with regression tests; then evaluation fixtures and run tracing before advanced judges/platforms.

## External references consulted

External product details can change. These references informed the October 21, 2026 assessment; repository findings are independent of vendor feature claims.

- [Gemini structured outputs](https://ai.google.dev/gemini-api/docs/structured-output): application validation remains necessary.
- [Gemini thinking](https://ai.google.dev/gemini-api/docs/generate-content/thinking?hl=en): thinking-token budgets/accounting and continuation signatures.
- [Gemini pricing](https://ai.google.dev/gemini-api/docs/pricing): standard Flash rates and billed thinking tokens.
- [OpenAI evaluation best practices](https://developers.openai.com/api/docs/guides/evaluation-best-practices): task-specific tests and human calibration.
- [OpenAI agent evaluation](https://developers.openai.com/api/docs/guides/agent-evals): trace grading and repeatable datasets.
- [OpenTelemetry GenAI conventions](https://github.com/open-telemetry/semantic-conventions-genai).
- [Braintrust Ruby SDK](https://github.com/braintrustdata/braintrust-sdk-ruby).
- [Langfuse SDKs](https://langfuse.com/docs/observability/sdk/overview) and [self-hosting](https://langfuse.com/self-hosting).
- [LangSmith tracing](https://docs.langchain.com/langsmith/observability-quickstart).
- [Arize Phoenix](https://arize.com/docs/phoenix/).
- [DeepEval datasets](https://deepeval.com/docs/evaluation-datasets).
- [Ragas evaluation](https://docs.ragas.io/en/stable/getstarted/rag_eval/).
