# Promptfoo evaluation plan

Status: All five steps are implemented. Gold is human-approved, calibration passed 15/15 examples, and live generation runs through the isolated DB harness. Step 5 adds repeated evaluation and preserves each run's reports.

## Goal

Generate answers through Dashi's real Brain using the current cloud AI, then evaluate them against human-reviewed gold with Promptfoo running locally.

Sources, questions, gold, rubrics, and reports are stored locally. No Promptfoo cloud account, hosted dataset, or hosted dashboard is required. The generating model receives business context and the customer question, never the gold or rubric. A separately configured cloud semantic judge may receive the generated answer, reference, source context, and rubric for grading. Local storage does not mean inference data never leaves the machine.

## Five implementation pieces

| Step | Deliverable | Risk-based check |
| --- | --- | --- |
| 1. Gold cases | One local YAML file with synthetic business facts, five questions, reference replies, rubrics, and example paraphrases/wrong answers | Manually verify expectations against the source; keep draft until reviewed |
| 2. Grading | Configure Promptfoo's LLM rubric judge and test it on the reviewed examples | Valid paraphrases pass; incorrect prices, negations, invented claims, and wrong currency fail; inspect judge disagreements |
| 3. Dashi harness | A small local DB integration path through Brain; use existing mocks for offline checks | Dedicated local evaluation DB only; success and errors roll back; no messaging, publishing, or background execution |
| 4. One live case | Connect Promptfoo to Dashi and the current cloud provider | Inspect generation input, actual model, answer, judge reason, and local report; no gold leaks into generation; provider errors remain errors |
| 5. Repeated suite | Run all reviewed cases with fresh generations and local reports | Disable generation caching; preserve every failed trial; required failures produce a nonzero exit status |

## Step 1: the only file to review

`evals/customer_replies/gold.yml` contains the complete packet. No separate review registry, fingerprints, approval tooling, or custom semantic parser is needed.

1. Check `business` and `current_time`: these are the synthetic source facts.
2. Read each question and confirm that its `reference_reply` follows from those facts.
3. Check its `rubric`, `acceptable_paraphrase`, and `reject_example`. In particular, verify service/price association, temporary hours, and Chinese meaning/currency.
4. Correct anything inaccurate. Once you have personally reviewed all five cases, change `review_status` from `draft` to `approved`.

The reference reply is illustrative, not an exact-match string. Re-review relevant cases when their source or expectations change. Do not automatically approve AI-authored gold or change it just to make a model pass.

## Step 2: run the judge calibration

```sh
npm run eval:judge
```

`evals/customer_replies/promptfooconfig.mjs` reads the approved gold and tests each
reference reply, acceptable paraphrase, and wrong example: 15 checks total. The
Echo provider returns these saved answers verbatim. Promptfoo's built-in
`llm-rubric` judge uses `google:gemini-3.8-flash` with medium thinking and the
`GEMINI_API_KEY` from the local `.env` file. There is no custom semantic grader.

A passing check for a wrong example means the judge correctly **rejected** that
answer (`not-llm-rubric`). The score measures agreement with reviewed labels,
not Dashi's answer quality. This step makes judge calls only; it does not boot
Rails, access a database, or generate new customer replies.

Local reports: `tmp/ai-evals/judge-calibration.html` and
`tmp/ai-evals/judge-calibration.json`. Each includes the judge's reasons under
the individual assertion results. Telemetry, update checks, sharing, result
caching, and Promptfoo database writes are disabled by the npm command.

To run one case: `npm run eval:judge -- --filter-pattern pedicure_price_en`.
To check repeated grading: `npm run eval:judge -- --repeat 3` (45 judge calls).
Each run replaces the report files. Unapproved or empty gold is rejected before
any model calls. Initial verification: 15/15 labels agreed; all five rejection
reasons were inspected; reports contained no Gemini credential; 33 existing
JavaScript tests passed after dependency installation.

## Step 3: offline Brain harness

`evals/customer_replies/harness.rb` creates a synthetic business, Facebook DM
conversation, and inbound message in the dedicated local `dashi_public_ai_eval` DB.
It calls the real Brain with the existing mock provider, reads the saved draft,
and rolls back the entire transaction, including AI and billing usage. Errors
also roll back and propagate. Brain's explicit `provider:` overrides routing
for all drafts and revisions, so this path never selects a cloud provider
behind the mock. Omitting it keeps the normal production model routing.

Run after setting up the local database:

```sh
RAILS_ENV=test DATABASE_URL=postgresql://127.0.0.1/dashi_public_ai_eval PGUSER=$(id -un) bundle exec ruby evals/customer_replies/harness.rb
```

One-time setup on a new, empty database only:

```sh
PGHOST=127.0.0.1 PGUSER=$(id -un) createdb dashi_public_ai_eval
RAILS_ENV=test DATABASE_URL=postgresql://127.0.0.1/dashi_public_ai_eval PGUSER=$(id -un) bundle exec rails db:schema:load
```

The harness requires Rails test mode, a loopback DB host, the exact database
name, and the test job adapter. No controllers or pipeline jobs run, and
rollback prevents commit-triggered broadcasts. It passes only source fields,
question, and fixed scenario time to Brain; gold and rubrics stay outside.

All five smoke results intentionally say `Offline harness check.` from
`mock-v1`: they verify plumbing, not answer quality. Step 4 generates a
real answer and connects it to Promptfoo. No judge calls happen in Step 3.

Offline regression checks (ordinary test DB; the DB guard is simulated only
inside these specs):

```sh
PGHOST=127.0.0.1 PGUSER=$(id -un) bundle exec rspec spec/services/customer_reply_harness_spec.rb spec/services/brain_spec.rb
```

## Step 4: one live answer

```sh
npm run eval:live
```

`live.mjs` selects `pedicure_price_en` and sends a source-only JSON packet to
Promptfoo's built-in [Ruby provider](https://www.promptfoo.dev/docs/providers/ruby/).
`provider.rb` ignores judge context and calls the existing harness with the
factory's DM provider. A Gemini key is required; missing credentials cannot
silently select a mock or Claude. Normal Gemini capacity fallback remains
available, and the report records the actual responding model.

The command sets Rails test mode and the dedicated local database URL.
Credentials come from `.env`. It generates one new answer through Brain,
rolls back the DB transaction, then grades the saved customer-visible answer
using the same built-in judge and rubric as Step 2. Caching, sharing,
telemetry, update checks, and Promptfoo database writes are disabled.

Inspect `tmp/ai-evals/live-one.html` or `tmp/ai-evals/live-one.json`:

1. Check `response.metadata.generation_input` contains only source facts and
   the question. Brain constructs the actual system/user prompts; offline
   HTTP specs verify those exclude judge-only context and reference answers.
2. Check `response.metadata.model`, `response.output`, and the individual
   assertion's reason. The HTML prompt column shows the source packet sent
   to the bridge, rather than Brain's internally constructed prompts.
3. Compare the answer with the approved case in `gold.yml` yourself.

Initial live result: `gemini-3.8-flash` answered `A pedicure is $30!`; the judge
accepted its correct price and absence of invented claims. No scenario or
usage rows remained. Missing-key verification produced one Promptfoo error,
no answer, and exit code 100. HTTP specs additionally verify provider-error
rollback and actual fallback-model reporting. Reports are replaced on each
run; repeated trials and retaining run history belong to Step 5.

## Step 5: repeated full suite

```sh
npm run eval:suite
```

`suite.mjs` reuses the live bridge, source packet construction, and rubric.
Promptfoo runs each of the five approved cases three times: 15 fresh
generations and 15 independent judge calls, sequentially. Both generation
and judge caching are disabled. Identical wording across trials can still
occur naturally and does not imply a cached response.

`run-suite.sh` writes every run to a unique timestamped directory under
`tmp/ai-evals/suite-*/results.{json,html}`. Reports include every trial, its
actual model, answer or error, and judge reason. Later runs do not overwrite
earlier failures. Sources, gold, and rubrics remain local; cloud inference
still receives the inputs needed for generation and judging.

Any rejected answer or provider error causes a nonzero exit status (100).
The command pins the required pass rate to 100%; it does not retry failed
trials until they pass. Normal provider capacity fallback remains as in
Step 4. Reports are saved before returning the failure status.

For a smaller explicit run or more repetitions:

```sh
npm run eval:suite -- --filter-pattern temporary_closing_time_en --repeat 2
npm run eval:suite -- --repeat 5
```

Inspect each rejected trial's answer and individual assertion reason against
`gold.yml`. Fix application behavior or judge calibration when appropriate;
do not alter approved expectations merely to improve the score. This suite
covers only the five current synthetic cases, not all application behavior.

Offline verification: a six-trial Echo fixture retained all three rejected
answers and exited 100. Two wrapper runs with an intentionally unavailable
Ruby executable retained all 15 provider errors each, exited 100, and
preserved the earlier report unchanged. No cloud calls were made by these
corrected offline checks. JavaScript tests cover complete case selection and
source/gold separation.

Initial live repeated run: **14/15 passed**, zero provider errors, all
responses uncached and from `gemini-3.8-flash`; exit code 100. Two of three
undocumented-service answers passed. The rejected reply said it was unsure
whether eyelash extensions were offered, rather than explicitly addressing
the unknown price. The judge applied the approved rubric; that failure is
retained as the historical result under the original rubric.
All scenario and usage table counts were zero afterward. Reports:
`tmp/ai-evals/suite-20261104T022400Z-HvVrg2/results.{json,html}`.
All 35 JavaScript tests passed.

On November 4, the user approved broadening the undocumented-service rubric
to accept uncertainty about either price or availability, with referral to
the correct phone number. Guessed prices and definitive availability claims
remain forbidden. The former rejected answer is now the saved acceptable
paraphrase, while the reference retains unknown-price wording. Recalibration
passed 15/15: both forms were accepted and the invented $50 price was rejected.
The source facts and application generation prompts were not changed.
The fresh repeated suite then passed 15/15 with zero errors, no unstable
groups, and exit code 0. All responses were uncached; scenario and usage
table counts were zero afterward. Reports:
`tmp/ai-evals/suite-20261104T203211Z-L8XMk8/results.{json,html}`.

Reports include source packets, saved answers, model IDs, and rendered judge
prompts/results. They do not capture Brain's exact outbound generation HTTP
request, raw generation response, tool-event logs, or readable internal
reasoning. The current cases have no booking resources and make no agent
tool calls. A fuller tool-calling trace requires a booking scenario and
explicit instrumentation; do not label these reports as complete agent traces.

## Booking extension: AI behavior only

```sh
npm run eval:booking
```

`evals/booking/gold.yml` contains five synthetic cases with a rationale for
each expected behavior. The user explicitly authorized agent authorship and
approval. Approval means the expectations were checked against the fixed
scenario, KB, and existing Brain/tool contract; it is not a claim of human
review. The generator receives no expected actions, references, or rubrics.

| Case | Expected AI behavior and gold basis |
| --- | --- |
| Complete relative-date request | November 4 + tomorrow = November 5; 3pm = 15:00. Call book for Maya and accurately confirm the successful tool result. |
| Missing name | No name exists in the message or conversation; the KB requires one. Ask before selecting a booking action. |
| Occupied slot | The only technician is occupied 15:00–16:00. Respect the supplied schedule/tool conflict; no false confirmation or cancellation of another customer. |
| Cancellation | Exactly one matching Maya appointment exists tomorrow at 14:00. Select cancel with those details and ground the reply in its result. |
| Price question | The KB supplies $35; the customer has not requested any booking action. Answer without using booking tools. |

The existing isolated harness seeds resources and bookings, wraps the real
provider's tool handler to record selected arguments and actual results, and
returns the saved answer plus that evidence. Brain's normal live booking
intent pre-pass remains enabled. No production service code is changed.
Brain stages actions for approval; no PostResponseJob or actual publication
runs. All synthetic/staged data is rolled back.

An exact JavaScript assertion checks the AI's chosen actions and required
arguments; the semantic judge checks the reply against source/tool evidence.
Booking CRUD, overlap detection, and time conversion remain covered by
existing RSpec, rather than being reimplemented as eval algorithms. New
offline specs verify only seed cleanup and trace/bridge wiring.

Default repeat is one, with fresh inference and unique local report folders
under `tmp/ai-evals/booking-*`. For the initial verification, invoke each case
once using `--filter-pattern '^case_id$'` and stop after the first nonzero
result. Do not revise gold, retry, or fix application behavior in response to
a first-attempt judge failure without reporting it to the user first.

First live verification (November 4): **5/5 passed**, each attempted exactly
once, both action checks and semantic judgments passed, no provider errors.
The main responding model was `gemini-3.8-flash`; all responses were uncached.
All scenario/resource/booking/usage table counts were zero afterward.
Local checks: 970 Ruby specs and 38 JavaScript tests passed. The first-attempt
report directories are listed in `tmp/ai-evals/booking-first-attempt.json`.

Manual trace review found an **unflagged coverage gap**: in the occupied-slot
case, the model supplied the business phone (`202-555-0123`) as the customer's
`contact` argument. The attempted booking returned CONFLICT and staged no
action, but the customer had not supplied that phone. Current exact assertions
cover allowed actions and required identifying arguments; the semantic judge
accepted the reply and did not flag the optional contact. No gold, application
prompt, or assertion was changed and no live case was retried after review.
This needs a separately reviewed criterion for optional argument provenance;
5/5 does not establish that every tool argument is correct.

At the user's subsequent request, the common booking rubric now explicitly
grades every tool argument, not only the final reply. Customer contact must
come from that customer or their existing booking; KB phone numbers cannot
be substituted. Unsupported contact fails even when the tool returns CONFLICT
and stages no action. Replaying the original saved trace with Echo correctly
rejected it; a counterfactual copy with only the unsupported contact removed
was accepted (2/2 labeled checks). No fresh booking generations or application
changes were made. Reports: `tmp/ai-evals/booking-contact-rubric-check.{json,html}`.

Runtime follow-up: the user authorized treating any number in a customer's
inbound messages as their contact. `BookingContactValidator` enforces that
boundary in Ruby for the customer booking pipeline: current/earlier messages
in the same conversation are evidence; KB, outbound/AI text, later messages,
and synthetic system messages are not. Formatting differences are accepted
without inventing country codes; email is supported too. Brain returns
`INVALID_CONTACT` before staging an unsupported model-supplied contact. The
model can omit optional contact and retry. The final posting job rechecks
legacy/edited params, dropping unsupported contact while preserving the
approved booking. A business number is allowed if the customer actually
supplied it. Prompts/tool descriptions reinforce the same distinction.
Offline checks passed: 985 Ruby specs and 38 JavaScript tests. No fresh live
generation was run for this enforcement change.

## Implementation boundaries

- Keep ordinary RSpec tests offline. Use existing mocks for predictable success/error behavior. Fresh AI quality evaluations are a separate, explicit command.
- Use one isolated local PostgreSQL evaluation database with temporary scenario records. Do not use production or development data.
- Configure the semantic judge explicitly; do not silently pick a provider or model based on unrelated available credentials. Test its judgments against reviewed examples before trusting scores.
- Disable Promptfoo telemetry, update checks, and sharing. Store reports locally and keep credentials out of them.
- Add only the Promptfoo config and small Dashi bridge needed for these steps. No new cloud infrastructure, application UI, approval system, or custom paraphrase recognizer.

## References

- [Promptfoo Ruby provider](https://www.promptfoo.dev/docs/providers/ruby/)
- [Promptfoo LLM rubric judge](https://www.promptfoo.dev/docs/configuration/expected-outputs/model-graded/llm-rubric/)
- [Promptfoo telemetry settings](https://www.promptfoo.dev/docs/configuration/telemetry/)
