# Dashi — 

> **Domain:** hellodashi.com
> **Tagline:** "Never miss a customer message again"
> **Target:** Immigrant-owned SMBs (5M+ US businesses)
> **Price:** $49/month
> **Stack:** Rails 8 + Hotwire + Tailwind/DaisyUI + Postgres + Sidekiq

---

## 1. Product Overview

Dashi is an AI assistant that monitors a small business's online channels (Facebook, Google, Instagram, Yelp), drafts contextual responses to customer inquiries using a per-business knowledge base, and sends the draft to the owner via SMS/WhatsApp/WeChat for one-tap approval. The owner never touches a dashboard — they just approve or edit via their preferred messaging app, in their native language.

### Core Loop

```
Customer messages on Facebook
  → Webhook hits Dashi
  → AI reads knowledge base + conversation history
  → AI drafts response in English (or customer's language)
  → Dashi sends draft to owner via SMS in Chinese/Vietnamese/Spanish
  → Owner replies "1" to approve (or edits)
  → Dashi posts response on Facebook
  → Owner's edit feeds back into KB for future improvement
```

### Why This Exists

A Vietnamese nail salon owner gets a Facebook message at 9 PM: "Do you do gel extensions? How much?" She doesn't see it until the next day. By then, the customer booked somewhere else. This happens 5-10x per week across millions of immigrant-owned businesses. The language barrier makes it worse — even when they see the message, composing an English response is friction.

Dashi makes the response happen in under 5 minutes, 24/7, without the owner learning any new software.

---

## 2. Architecture

### Three-Layer Design

```
┌─────────────────────────────────────────────┐
│              INBOUND LAYER                   │
│  Facebook Webhooks · Google Webhooks ·       │
│  Instagram · Yelp · Email (future)          │
│  Each platform = one adapter                │
└─────────────────┬───────────────────────────┘
                  │ Normalized InboundMessage
┌─────────────────▼───────────────────────────┐
│                BRAIN LAYER                   │
│  Knowledge Base Retrieval · Prompt Builder · │
│  AI Provider (pluggable) · Confidence Score ·│
│  Gap Detection · Learning Loop              │
│  Language Detection · Translation           │
└─────────────────┬───────────────────────────┘
                  │ DraftResponse
┌─────────────────▼───────────────────────────┐
│              OUTBOUND LAYER                  │
│  SMS (Twilio) · WhatsApp · WeChat ·         │
│  Telegram · Platform Reply APIs             │
│  Each channel = one adapter                 │
└─────────────────────────────────────────────┘
```

Every inbound platform normalizes to a common `InboundMessage` struct. Every outbound channel implements a common `NotificationAdapter` interface. The Brain is platform-agnostic — it takes a message and a business context, produces a draft.

### Data Model (Simplified)

```ruby
# Core table — one per business
create_table :businesses do |t|
  t.string :name
  t.string :owner_name
  t.string :preferred_language        # zh, vi, es, ko, etc.
  t.string :notification_channel      # sms, whatsapp, telegram, wechat
  t.string :notification_address      # phone number or platform OpenID
  t.text :knowledge_base              # PLAINTEXT MARKDOWN — see KB section
  t.string :timezone
  t.timestamps
end

# Every inbound customer message
create_table :inbound_messages do |t|
  t.references :business
  t.string :platform                  # facebook, google, instagram, yelp
  t.string :platform_message_id
  t.string :customer_name
  t.text :customer_message
  t.text :ai_draft
  t.text :owner_response              # what owner actually approved/edited
  t.string :status                    # pending, approved, edited, rejected, expired
  t.float :confidence_score
  t.string :ai_provider               # claude-sonnet-4-5, gpt-4o, etc.
  t.integer :ai_latency_ms
  t.integer :ai_input_tokens
  t.integer :ai_output_tokens
  t.float :ai_cost_cents
  t.timestamps
end

# Track onboarding conversation and wizard interactions
create_table :wizard_interactions do |t|
  t.references :business
  t.string :business_type             # nail_salon, restaurant, etc.
  t.string :question_key
  t.text :question_text
  t.string :action                    # answered, skipped, edited
  t.text :answer_value
  t.text :ai_prefilled_value          # if AI pre-filled and owner changed it
  t.integer :position
  t.integer :total_questions
  t.integer :dwell_time_ms            # how long they looked before acting
  t.timestamps
end
```

---

## 3. Knowledge Base Design

### Philosophy: Plaintext, Not Schema

The knowledge base is a markdown document per business, stored in a single `text` column. Not structured fields. Not a JSON blob. Not a normalized set of tables.

Why: Every business has different relevant attributes. A nail salon has services and pricing. A restaurant has a menu. A tax preparer has specialties and deadlines. A mobile dog groomer has a service area. You cannot schema your way through this. Adding a new piece of information should never require a migration.

### Example KB

```markdown
# Lucky Nails
Nail salon in Fremont, CA

## Location
3847 Fremont Blvd, Fremont CA 94536
Free parking in strip mall lot

## Hours
Tue-Sat 9am-7pm (Saturday closes 6pm)
Sunday 10am-5pm
Closed Monday

## Services & Pricing
Gel manicure - $35
Acrylic full set - $50
Dip powder - $40
Pedicure - $30
Waxing available, ask for pricing

## Policies
Walk-ins welcome, appointments preferred
Cash and card accepted, no checks
Groups of 4+ please call ahead

## Language
Owner speaks Vietnamese and English
Staff speaks English
```

### How the KB Is Used

When drafting a response, the entire KB is injected into the system prompt:

```ruby
system_prompt = <<~PROMPT
  You are responding on behalf of #{business.name}.

  Here is everything you know about this business:
  #{business.knowledge_base}

  Draft a response to this customer inquiry.
  Be helpful, friendly, and accurate.
  Only state facts present in the knowledge base.
  If you don't know something, say so politely.
PROMPT
```

At the scale of a single business's KB (500-2000 words), the entire document fits trivially in any LLM's context window. No vector search, no embeddings, no retrieval pipeline needed.

### KB Tiering Strategy

**Tier 1 — Auto-ingested (zero effort):** When owner connects Facebook/Google, crawl existing info — hours, address, category, photos, reviews. Build initial KB automatically.

**Tier 2 — 5-minute conversational wizard:** AI-driven onboarding chat fills gaps. "I see you're a nail salon on Fremont Blvd. Do you also do waxing? What's your price range?" See Onboarding section.

**Tier 3 — Continuous learning:** Every time the owner edits an AI draft, the system learns. Owner changes "$35" to "$40" → KB updates pricing. Owner adds "we're closed for Tet next week" → KB gets a temporary note.

### KB Updates via Owner Edits

When an owner edits an AI draft before approving, that edit is a signal:

```ruby
# After owner edits and approves
if message.status == "edited"
  DraftDiffService.analyze(
    original: message.ai_draft,
    edited: message.owner_response,
    knowledge_base: business.knowledge_base
  )
  # AI determines if this is a KB correction or a one-time preference
  # If correction (e.g., price change), update KB automatically
  # If preference (e.g., tone adjustment), log for prompt tuning
end
```

---

## 4. AI Provider Abstraction

### Interface

```ruby
# app/services/ai/provider.rb
module AI
  class Provider
    def draft(prompt:, system:, context: [], max_tokens: 500)
      raise NotImplementedError
    end

    def extract(prompt:, system:, schema:)
      raise NotImplementedError
    end

    def detect_language(text)
      raise NotImplementedError
    end
  end
end
```

### Adapter Example (Claude)

```ruby
# app/services/ai/providers/claude_provider.rb
module AI
  module Providers
    class ClaudeProvider < Provider
      def draft(prompt:, system:, context: [], max_tokens: 500)
        start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        response = client.messages(
          model: "claude-sonnet-4-5-20250514",
          system: system,
          messages: [{ role: "user", content: prompt }],
          max_tokens: max_tokens
        )
        elapsed = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start) * 1000).to_i

        AI::DraftResponse.new(
          text: response.content.first.text,
          model: "claude-sonnet-4-5",
          latency_ms: elapsed,
          input_tokens: response.usage.input_tokens,
          output_tokens: response.usage.output_tokens,
          cost_cents: compute_cost(response.usage)
        )
      end
    end
  end
end
```

### Router Pattern

Different providers can be used for different tasks:

```ruby
# config/initializers/ai.rb
AI_ROUTER = AI::RouterProvider.new(
  draft: AI::Providers::ClaudeProvider.new,       # best quality for customer-facing
  extract: AI::Providers::OpenAIProvider.new,      # best at structured extraction
  detect: AI::Providers::GeminiFlashProvider.new   # cheapest for language detection
)
```

### Benchmark Provider

For development, run providers side-by-side and log results:

```ruby
class BenchmarkProvider < Provider
  def draft(prompt:, system:, **kwargs)
    results = providers.map { |p| p.draft(prompt:, system:, **kwargs) }
    log_comparison(prompt, results)  # write to S3 for analysis
    results.first  # return primary provider's result
  end
end
```

### Brain Layer

All business logic lives in the Brain, NOT in provider adapters:

```ruby
# app/services/brain.rb
class Brain
  def initialize(provider: AI_ROUTER)
    @provider = provider
  end

  def handle_message(business, inbound_message)
    system = build_system_prompt(business)
    prompt = build_user_prompt(inbound_message, business)

    draft = @provider.draft(prompt:, system:)

    # Confidence scoring — provider-agnostic
    draft.confidence = score_confidence(draft, business)

    # Gap detection — did the AI hedge or say "I don't know"?
    draft.gaps = detect_knowledge_gaps(draft.text)

    draft
  end

  private

  def build_system_prompt(business)
    <<~PROMPT
      You are responding on behalf of #{business.name}.
      Here is everything you know about this business:
      #{business.knowledge_base}
      ...
    PROMPT
  end
end
```

---

## 5. Onboarding: Conversational Wizard

### Philosophy: It's a Chat, Not a Stepper

The onboarding wizard is NOT a fixed set of steps with branching logic. It's a conversation driven by the AI, which adapts based on how much context is already available.

### Variable Starting States

**State A — blank slate:** Owner just signed up, connected nothing. AI asks: "What's your business name and what do you do?"

**State B — partial data:** Owner connected Facebook. We pulled name, category, hours. AI says: "Looks like Lucky Nails is a nail salon on Fremont Blvd, open Tue-Sat. Is that right?"

**State C — rich data:** Google + Facebook + Yelp all crawled. AI presents a summary for confirmation: "Here's what I've got — anything wrong or missing?"

### Implementation

One chat UI component. One endpoint. One system prompt. The AI handles all branching.

```ruby
# app/services/onboarding_service.rb
class OnboardingService
  def process_response(business, message)
    history = business.onboarding_messages.ordered

    result = ai.chat(
      system: onboarding_prompt(business.known_context),
      messages: history,
      new_message: message,
      tools: [extract_business_facts_tool]
    )

    # AI calls save_business_fact tool as it extracts info
    if result.tool_calls.any?
      update_knowledge_base(business, result.extracted_facts)
    end

    business.onboarding_messages.create(role: :assistant, content: result.response)
  end

  private

  def onboarding_prompt(context)
    <<~PROMPT
      You are onboarding a new business owner onto Dashi.
      Here is everything we already know: #{context.to_json}

      Your job:
      1. Confirm what we're confident about (don't re-ask)
      2. Ask about what we're uncertain about
      3. Fill gaps we have no data for
      4. Keep it conversational — 2-3 questions at a time, not 20
      5. When you learn a new fact, call save_business_fact

      If we know nothing, start with: what's your business and what do you do?
      If we know a lot, present a summary and ask for corrections.
    PROMPT
  end
end
```

### Completion Threshold

No step counter. No progress bar. Onboarding is "complete" when enough is known:

```ruby
def onboarding_complete?(business)
  kb = business.knowledge_base
  kb.present? &&
  kb.include?(business.name) &&
  kb.match?(/hours|schedule|open/i) &&
  business.onboarding_confirmed?  # owner said "looks good"
end
```

### Wizard Interaction Tracking

Every question asked, answered, skipped, or edited is logged for aggregate analysis:

```ruby
# Tracked per interaction
{
  business_type: "nail_salon",
  question_key: "parking_availability",
  action: "skipped",         # answered | skipped | edited
  dwell_time_ms: 1200,       # did they read it, or blast past?
  position: 7,
  total_questions: 12
}
```

**Value from skip data:**
- After 50 nail salons, discover 90% skip "gift cards?" → remove from nail salon wizard
- Feed skip patterns back into system prompt so AI asks better questions
- Edits to pre-filled values = feedback on data source accuracy

---

## 6. Notification Channels

### Owner-Facing (How Owner Receives Drafts)

| Channel | Phase | API | Cost | Notes |
|---------|-------|-----|------|-------|
| SMS (Twilio) | MVP | Twilio REST API | ~$0.01/msg | Universal fallback, zero friction |
| Telegram | 2 | Bot API via @BotFather | Free | No approval needed, owner starts chat with bot |
| WhatsApp | 3 | Meta Cloud API | Free (conversation-based) | Needs Meta Business verification, 24hr window |
| WeChat | 3-4 | Official Account API | Free | Needs Chinese business entity (family connection available) |
| KakaoTalk | 4+ | Alim Talk API | Per message | Needs Korean business registration |
| Zalo | 4+ | Official Account API | Free tier | Needs Vietnamese business registration |

### Community Coverage

| Community | Primary Channel | Secondary |
|-----------|----------------|-----------|
| Chinese | WeChat | SMS |
| Vietnamese | Zalo | WhatsApp, SMS |
| Korean | KakaoTalk | SMS |
| Latino | WhatsApp | SMS, Facebook Messenger |
| Indian | WhatsApp | SMS, Telegram |

**SMS + WhatsApp covers ~90% of the immigrant SMB market.** Two channels, not ten.

### Customer-Facing (Where Responses Are Posted)

These use platform APIs (Meta Graph API, Google Business Profile API, etc.) to post the approved response back where the customer sent it.

### WeChat-Specific Architecture

WeChat templates can't contain dynamic AI text. The flow uses templates as a doorbell:

1. Customer messages on Facebook
2. AI drafts response
3. Dashi sends WeChat **template**: "新客户咨询来自 John Smith (Facebook)，点击查看"
4. Owner taps → opens 48-hour customer service message window
5. Dashi sends **freeform message** with full AI draft + approve/edit options
6. Owner replies "1" → response posted to Facebook

The template is approved once by WeChat and reused forever. All dynamic content flows through the freeform customer service message channel. No template-per-response needed.

WeChat requires a Chinese business license (营业执照). With family entity available, setup takes ~1-2 weeks of paperwork vs 6-12 months for a US company starting from scratch. This is a genuine competitive moat — no US competitor (Podium, Birdeye, etc.) has WeChat integration.

---

## 7. Tech Stack Decisions

### Rails 8 + Hotwire (NOT React)

**Why Rails 8:**
- CRUD-heavy SaaS with background jobs, webhooks, API integrations — Rails' sweet spot
- ActiveJob + Sidekiq handles all async work (webhook processing, AI calls, SMS delivery)
- ActiveRecord for business/KB/message models
- Solid Cable (WebSockets without Redis), Solid Queue (jobs without Redis) — built into Rails 8
- Kamal 2 for deployment, built-in authentication generator
- Mature gems for everything: omniauth (OAuth), twilio-ruby, sidekiq-cron

**Why NOT React:**
- The product's UX thesis is "the owner doesn't use a web dashboard"
- UI surfaces: onboarding chat, optional dashboard (Phase 4), admin panel — all simple forms/tables
- No drag-drop canvas, no real-time collaborative editor, no complex nested interactive UI
- Adding React = separate frontend app, build pipeline, API serialization, CORS, token auth — unnecessary
- Hotwire + Turbo + Stimulus handles everything through Series A

**Drag-and-drop file upload:** Handled by a 30-line Stimulus controller using browser native Drag/Drop API + Active Storage direct uploads to S3. No React needed.

**Embeddable chat widget (Phase 4):** Standalone Preact or vanilla JS widget, separate from main Rails app.

### Tailwind + DaisyUI

**Why DaisyUI:**
- 35+ built-in themes, swappable with one line: `<html data-theme="corporate">`
- Custom themes via CSS variables
- Pre-styled components (buttons, modals, dropdowns, tabs, cards, toggles)
- Just CSS classes — no JavaScript runtime, no framework collision with Stimulus
- Clean modern look, closer to Material Design than Bootstrap

**Why not Bootstrap:** Dated aesthetic, its JS fights with Stimulus/Turbo.
**Why not MUI:** React library, incompatible with Hotwire.
**Why not Flowbite:** More opinionated, ships its own JS.

### Database

Postgres. No Redis needed for MVP thanks to Solid Cable and Solid Queue. Add Redis later only if Sidekiq demands it at scale.

---

## 8. Platform Integration Details

### Meta (Facebook + Instagram)

**Required OAuth permissions:**
- `pages_manage_metadata` — edit Page info
- `pages_manage_posts` — publish content
- `pages_messaging` — respond to DMs (core functionality)
- `pages_read_engagement` — see comments and reactions
- `instagram_basic` + `instagram_content_publish` — Instagram integration
- `business_management` — manage business assets

**Meta App Review:** Required before production use. Submit demo, privacy policy, clear explanation. Takes 2-6 weeks with possible back-and-forth. One-time process.

**Page creation via API:** Possible if owner has personal Facebook account and OAuth's in. Agent can programmatically create Business Page, fill info from KB, generate initial posts. Owner never touches Facebook directly. Deferred to Phase 4-5 due to advanced permission requirements.

### Google Business Profile

Hardest integration. No API for creating new listings. Requires manual verification (postcard, phone call, or video). Can monitor and respond to reviews via API once verified. Defer creation assistance to Phase 4-5 with guided SMS walkthrough.

### Social Account Creation Agent (Phase 4-5)

Premium feature — $149 "Launch Package" one-time fee for turnkey setup:
- Create Facebook Business Page via API
- Fill all info from KB
- Generate 20 initial posts, schedule content
- Guide Google verification via SMS walkthrough
- Then $49/mo ongoing

Requires: Meta App Review with advanced permissions, business verification, marketing ops hire. Not MVP scope.

---

## 9. Development Phases

### Phase 1 — MVP (Weeks 1-4)
- Single business (mom's mattress store)
- Facebook Messenger webhook → AI draft → SMS to owner → response posted
- Manual KB setup (hardcoded markdown)
- SMS via Twilio
- Success metric: Mom responds to 90%+ inquiries within 5 minutes (vs 30% within 24hr currently)

### Phase 2 — Beta (Months 2-3)
- 5-10 businesses from Bay Area Chinese community
- Conversational onboarding wizard
- Auto-KB from Facebook/Google crawling
- Owner edit learning loop
- Google review monitoring + response

### Phase 3 — Launch (Months 3-6)
- Stripe billing ($49/mo)
- WhatsApp Business API integration
- Multi-language support (Chinese, Vietnamese, Spanish)
- Instagram integration

### Phase 4 — Growth (Months 6-12)
- Optional web dashboard
- Social account creation agent ($149 one-time)
- Embeddable chat widget
- WeChat integration (via family Chinese entity)
- Telegram bot for owner notifications

### Phase 5 — Scale (Post-seed)
- KakaoTalk, Zalo, LINE integrations
- Weekly AI-generated performance digests
- Aggregated market intelligence (anonymized cross-business insights)
- Community connector program for field onboarding

---

## 10. Positioning & Marketing

### DO NOT Lead with "AI"

AI fatigue is real in the English-speaking SMB market. The target immigrant market hasn't experienced it yet, but position to never trigger it.

**The product is an AI tool. The marketing is a productivity tool. The pitch is a revenue tool.**

- Bad: "AI-powered multilingual customer communication platform"
- Good: "Never miss a customer message again"
- Better: "Your after-hours front desk for $49/month"
- For Chinese market: "Dashi帮你回复客户" (Dashi helps you respond to customers)

The word "AI" appears in investor decks, blog posts, and hiring pages. Never in customer-facing marketing.

**Frame it as hiring help, not buying software.** "Like hiring a receptionist for $49/month." In Chinese business culture: 助手 (assistant) or 小秘 (secretary) — immediately understood and valued.

---

## 11. FAQ — Technical Decisions Evaluated

### Q: Why plaintext KB instead of structured database fields?

Every business has different relevant attributes. A nail salon has parking info, a mobile dog groomer doesn't. A restaurant has a menu, a tax preparer has specialties. You can't schema your way through this diversity. Adding new info = appending a line to a markdown document, not running a migration. The LLM reads the entire KB in the prompt — it doesn't need columns, it needs context.

### Q: Why not use embeddings/vector search for the KB?

At the scale of a single business (500-2000 words of KB text), the entire document fits in any LLM's context window with room to spare. Vector search adds complexity (embedding pipeline, vector DB, chunking strategy, retrieval tuning) to solve a problem that doesn't exist at this scale. Revisit only if individual KBs grow past 10K+ words, which is unlikely.

### Q: Why Rails over Node.js?

Both work. The product is CRUD-heavy SaaS with background jobs and webhooks — Rails' sweet spot. Framework doesn't matter at sub-1000 businesses. Rails 8's built-in Solid Cable/Queue eliminates Redis dependency. Previous Rails 4-5 experience (2018) makes the ramp quick. Either choice gets to MVP in the same timeframe.

### Q: Why Hotwire instead of React?

The product's core UX is SMS/WhatsApp, not a web dashboard. Web UI surfaces (onboarding, optional dashboard, admin) are simple forms and tables. No complex SPA needs. Adding React = separate frontend app, build pipeline, API serialization, CORS config — all unnecessary. Hotwire + Stimulus handles everything needed through Series A.

### Q: Can WeChat templates handle dynamic AI-generated messages?

No. Templates are rigid (fixed structure, variable placeholders, WeChat-approved). Solution: templates are just the notification bell. Owner taps template → opens 48-hour freeform message window → AI draft delivered as a regular message. One template approved once, reused forever.

### Q: Do all messaging apps need a business API account?

Yes, but you (Dashi) get ONE account per platform, not one per customer. All business owners route through your single WhatsApp Business number or Telegram bot. Backend multiplexes. The owner's only action is a one-time onboarding tap to connect.

### Q: How hard is WeChat integration?

Without a Chinese entity: nearly impossible (6-12 months, $5-10K to set up WFOE). With family's existing Chinese business license (营业执照): ~1-2 weeks of paperwork. Need: current business license, legal rep's ID for verification, bank account for micro-deposit confirmation. API documentation is in Chinese (advantage: Example Owner reads Chinese). REST endpoints, JSON payloads, standard OAuth 2.0.

### Q: Should the onboarding wizard have a state machine with branching paths?

No. That explodes combinatorially with every new data source. Instead: one chat interface, one system prompt, one endpoint. Assemble a context object of everything known (could be empty, could be rich), hand it to the AI, let the AI navigate the conversation. The AI handles all branching. Total code: one chat UI component, one service class, one prompt.

### Q: How do we track when users skip wizard questions?

Log every interaction (answered, skipped, edited) with dwell time. Skip in 200ms = fatigue (blasting through). Skip in 3 seconds = read it, deemed irrelevant. Different signals. After N businesses of the same type, feed skip patterns back into prompt construction. Questions that get skipped 90% of the time for a business type get deprioritized automatically.

### Q: How do we handle the AI provider abstraction?

Clean interface + adapter pattern. Each provider is a thin adapter (~30 min to implement) that maps our interface to the specific API's format. All business logic (confidence scoring, gap detection, prompt construction, learning loop) lives in the Brain class, never in adapters. Router pattern allows different providers for different tasks (e.g., Claude for drafting, GPT-4o for image extraction, Gemini Flash for cheap language detection).

### Q: What about competitors (Podium, Birdeye, Yelp)?

They charge $249-399/mo, target English-speaking SMBs, require dashboard interaction, and have no SMS approval flow, no native language support, and no immigrant-first design. None have WeChat. The gap isn't features — it's that no one is building for the 5M+ immigrant-owned businesses that need a fundamentally different interaction model.

### Q: Is this a defensible business or just a thin API wrapper?

Multiple moats compound over time: per-business KB that improves with every interaction (data network effect), WeChat/KakaoTalk/Zalo integrations no US competitor has, community trust and distribution through ethnic business networks, aggregated anonymized market intelligence across thousands of businesses (Phase 5 data asset). Day one it's an API wrapper. Month 12 it's a knowledge graph of immigrant small business operations that no one else has.

---

## 12. Key Metrics

**MVP Success (Phase 1):**
- Mom responds to 90%+ of inquiries within 5 minutes
- Current baseline: ~30% response rate within 24 hours

**Beta Success (Phase 2):**
- 5-10 paying businesses at $49/mo
- >80% draft approval rate (owner hits approve without editing)
- <5 min median response time across all businesses

**Launch Success (Phase 3):**
- 50+ paying businesses
- <$3/mo variable cost per business (AI + SMS)
- NPS > 50

**Scale Target:**
- $49/mo × 2,000 businesses = $1.2M ARR = real company

---

## 13. Unit Economics

| Item | Cost |
|------|------|
| Revenue per business | $49/mo |
| AI cost (Claude/GPT) | ~$0.50-1.00/mo per business |
| SMS (Twilio) | ~$0.50-1.00/mo per business |
| Infrastructure (hosting, DB) | ~$0.10-0.50/mo per business at scale |
| **Variable cost per business** | **~$1-3/mo** |
| **Gross margin** | **90%+** |

---

## 14. File Structure (Planned)

```
app/
├── controllers/
│   ├── webhooks/
│   │   ├── facebook_controller.rb
│   │   ├── google_controller.rb
│   │   └── instagram_controller.rb
│   ├── onboarding_controller.rb
│   ├── dashboard_controller.rb        # Phase 4
│   └── admin/
│       └── businesses_controller.rb
├── models/
│   ├── business.rb
│   ├── inbound_message.rb
│   ├── onboarding_message.rb
│   └── wizard_interaction.rb
├── services/
│   ├── brain.rb                        # Core AI orchestration
│   ├── onboarding_service.rb
│   ├── draft_diff_service.rb           # KB learning from edits
│   ├── ai/
│   │   ├── provider.rb                 # Base interface
│   │   ├── router_provider.rb
│   │   ├── benchmark_provider.rb
│   │   └── providers/
│   │       ├── claude_provider.rb
│   │       ├── openai_provider.rb
│   │       └── gemini_provider.rb
│   ├── inbound/
│   │   ├── facebook_adapter.rb
│   │   ├── google_adapter.rb
│   │   └── instagram_adapter.rb
│   └── outbound/
│       ├── notification_adapter.rb     # Base interface
│       ├── sms_adapter.rb              # Twilio
│       ├── whatsapp_adapter.rb
│       ├── telegram_adapter.rb
│       └── wechat_adapter.rb
├── jobs/
│   ├── process_webhook_job.rb
│   ├── draft_response_job.rb
│   ├── send_notification_job.rb
│   ├── post_response_job.rb
│   └── crawl_business_info_job.rb
└── views/
    ├── onboarding/                     # Turbo Frames chat
    └── admin/                          # Basic CRUD
```
