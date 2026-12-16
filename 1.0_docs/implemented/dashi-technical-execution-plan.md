# Dashi — Technical Execution Plan (ARCHIVED)

> **Status: Fully implemented.** Phases 0-3 are all built and in the codebase.
> This file is kept as a historical reference for the original design decisions
> and code blueprints. For current feature status, see `../current-feature-set.md`.
> For planned work, see `../roadmap.md`.

---

## 0. Foundation

**Prerequisite:** Ruby 3.3+, Rails 8, PostgreSQL running locally.

### 0.1 Scaffold Rails App

```bash
rails new . --database=postgresql --css=tailwind --skip-jbuilder --skip-test --force
```

- `--skip-test` — we use RSpec
- `--force` — run inside existing repo (preserves `docs/`, `.git`)
- Rails 8 gives us Solid Queue, Solid Cable, Solid Cache out of the box (no Redis)

### 0.2 Gems

Add to `Gemfile`:

```ruby
# AI & External Services
gem "ruby-anthropic"             # Claude API client
gem "twilio-ruby"                # Twilio SMS
gem "koala"                      # Facebook Graph API

# Background Jobs (use Sidekiq when Solid Queue isn't enough, or just use Solid Queue to start)
gem "sidekiq"

# Security
gem "rack-attack"                # Rate limiting

# Logging
gem "lograge"                    # Structured request logging

group :development, :test do
  gem "rspec-rails"
  gem "factory_bot_rails"
  gem "faker"
  gem "dotenv-rails"
end

group :test do
  gem "shoulda-matchers"
  gem "webmock"
  gem "vcr"
end
```

Run `bundle install`.

### 0.3 DaisyUI

```bash
# From project root — Rails 8 uses importmap by default, but Tailwind is standalone
npm init -y                       # creates package.json if not present
npm install -D daisyui@latest
```

In `app/assets/tailwind/application.css`, add the DaisyUI import:

```css
@import "tailwindcss";
@plugin "daisyui";
```

Set a default theme in `app/views/layouts/application.html.erb`:

```html
<html data-theme="corporate">
```

### 0.4 RSpec

```bash
rails generate rspec:install
```

Configure `spec/rails_helper.rb`:

```ruby
RSpec.configure do |config|
  config.include FactoryBot::Syntax::Methods
end

Shoulda::Matchers.configure do |config|
  config.integrate do |with|
    with.test_framework :rspec
    with.library :rails
  end
end
```

### 0.5 Environment & Credentials

Create `.env.example` (checked into git):

```env
# Facebook
FACEBOOK_APP_ID=
FACEBOOK_APP_SECRET=
FACEBOOK_VERIFY_TOKEN=
FACEBOOK_PAGE_ACCESS_TOKEN=

# Twilio
TWILIO_ACCOUNT_SID=
TWILIO_AUTH_TOKEN=
TWILIO_PHONE_NUMBER=

# Anthropic
ANTHROPIC_API_KEY=

# Database
DATABASE_URL=postgresql://localhost/dashi_development
```

For production, use `rails credentials:edit` instead of ENV vars.

### 0.6 Database Setup

```bash
rails db:create
```

### 0.7 Directory Structure

Create the service layer skeleton (empty dirs for now):

```
app/services/
├── ai/
│   ├── providers/
├── inbound/
└── outbound/
```

### 0.8 Foundation Checklist

- [ ] Rails app boots (`rails server`)
- [ ] DaisyUI renders (create a test page with a `btn btn-primary`)
- [ ] RSpec runs (`bundle exec rspec` — 0 examples, 0 failures)
- [ ] PostgreSQL connected (`rails db:create` succeeds)
- [ ] `.env.example` committed

---

## Phase 1 — MVP: Single Business, Facebook → SMS

**Goal:** Mom's mattress store responds to 90%+ of Facebook inquiries within 5 minutes.

**Scope:** One hardcoded business. Facebook Messenger inbound. AI drafts. SMS to owner. Owner approves via SMS reply. Response posted back to Facebook.

### 1.1 Models & Migrations

#### `businesses`

```bash
rails g model Business \
  name:string \
  owner_name:string \
  preferred_language:string \
  notification_channel:string \
  notification_address:string \
  knowledge_base:text \
  timezone:string \
  facebook_page_id:string \
  facebook_page_token:string
```

Add to migration before running:
- `default: "en"` on `preferred_language`
- `default: "sms"` on `notification_channel`
- `default: "America/Los_Angeles"` on `timezone`
- `add_index :businesses, :facebook_page_id, unique: true`

Model:
```ruby
class Business < ApplicationRecord
  encrypts :facebook_page_token                         # Rails 8 encryption
  validates :name, :notification_address, presence: true
  has_many :conversations, dependent: :destroy
end
```

#### `conversations`

```bash
rails g model Conversation \
  business:references \
  platform:string \
  platform_conversation_id:string \
  customer_name:string \
  customer_platform_id:string \
  status:integer
```

Add to migration:
- `default: 0` on `status`
- `add_index :conversations, [:platform, :platform_conversation_id], unique: true`

Model:
```ruby
class Conversation < ApplicationRecord
  belongs_to :business
  has_many :messages, dependent: :destroy

  enum :status, { active: 0, archived: 1 }

  validates :platform, :platform_conversation_id, presence: true
end
```

#### `messages`

```bash
rails g model Message \
  conversation:references \
  direction:integer \
  platform_message_id:string \
  content:text \
  ai_draft:text \
  owner_response:text \
  status:integer \
  confidence_score:float \
  ai_provider:string \
  ai_latency_ms:integer \
  ai_input_tokens:integer \
  ai_output_tokens:integer \
  ai_cost_cents:float
```

Add to migration:
- `default: 0` on `direction`
- `default: 0` on `status`
- `add_index :messages, [:conversation_id, :created_at]`

Model:
```ruby
class Message < ApplicationRecord
  belongs_to :conversation
  has_one :business, through: :conversation

  enum :direction, { inbound: 0, outbound: 1 }
  enum :status, {
    pending_draft: 0,
    pending_approval: 1,
    approved: 2,
    edited: 3,
    rejected: 4,
    expired: 5,
    sent: 6
  }

  validates :content, presence: true, if: :inbound?
  scope :pending, -> { where(status: :pending_approval) }
  scope :recent_in_conversation, -> { order(created_at: :desc).limit(10) }
end
```

Run `rails db:migrate`.

### 1.2 AI Provider Abstraction

#### `app/services/ai/response.rb`

Data object returned by all providers:

```ruby
module AI
  class Response
    attr_accessor :text, :model, :latency_ms, :input_tokens, :output_tokens, :cost_cents

    def initialize(text:, model:, latency_ms:, input_tokens:, output_tokens:, cost_cents:)
      @text = text
      @model = model
      @latency_ms = latency_ms
      @input_tokens = input_tokens
      @output_tokens = output_tokens
      @cost_cents = cost_cents
    end
  end
end
```

#### `app/services/ai/provider.rb`

Abstract base — all providers implement this:

```ruby
module AI
  class Provider
    def draft(prompt:, system:, max_tokens: 500)
      raise NotImplementedError
    end
  end
end
```

#### `app/services/ai/providers/claude_provider.rb`

First concrete adapter:

```ruby
module AI
  module Providers
    class ClaudeProvider < Provider
      MODEL = "claude-sonnet-4-5-20250514"

      def initialize(client: nil)
        @client = client || Anthropic::Client.new(access_token: credentials.anthropic_api_key)
      end

      def draft(prompt:, system:, max_tokens: 500)
        start = Process.clock_gettime(Process::CLOCK_MONOTONIC)

        response = @client.messages(
          parameters: {
            model: MODEL,
            system: system,
            messages: [{ role: "user", content: prompt }],
            max_tokens: max_tokens
          }
        )

        elapsed_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start) * 1000).to_i
        usage = response["usage"]

        AI::Response.new(
          text: response.dig("content", 0, "text"),
          model: MODEL,
          latency_ms: elapsed_ms,
          input_tokens: usage["input_tokens"],
          output_tokens: usage["output_tokens"],
          cost_cents: compute_cost(usage)
        )
      end

      private

      def credentials
        Rails.application.credentials
      end

      def compute_cost(usage)
        # Claude Sonnet: $3/M input, $15/M output (as of 2025)
        input_cost = (usage["input_tokens"] / 1_000_000.0) * 300  # cents
        output_cost = (usage["output_tokens"] / 1_000_000.0) * 1500
        (input_cost + output_cost).round(4)
      end
    end
  end
end
```

### 1.3 Brain Service

`app/services/brain.rb` — the core orchestrator. Platform-agnostic.

```ruby
class Brain
  def initialize(provider: AI::Providers::ClaudeProvider.new)
    @provider = provider
  end

  # Main entry point: takes an inbound message, returns an AI::Response
  def handle_inbound(message)
    conversation = message.conversation
    business = conversation.business

    system = build_system_prompt(business)
    prompt = build_user_prompt(message, conversation)

    response = @provider.draft(prompt: prompt, system: system)

    # Save AI metadata on the message
    message.update!(
      ai_draft: response.text,
      ai_provider: response.model,
      ai_latency_ms: response.latency_ms,
      ai_input_tokens: response.input_tokens,
      ai_output_tokens: response.output_tokens,
      ai_cost_cents: response.cost_cents,
      confidence_score: score_confidence(response.text, business),
      status: :pending_approval
    )

    response
  end

  private

  def build_system_prompt(business)
    <<~PROMPT
      You are responding on behalf of #{business.name}.

      Here is everything you know about this business:
      #{business.knowledge_base}

      Rules:
      - Be helpful, friendly, and concise.
      - Only state facts present in the knowledge base above.
      - If you don't know something, say so politely and suggest they call or visit.
      - Keep responses under 3 sentences unless the question requires more detail.
      - Do not invent hours, prices, or services not listed above.
    PROMPT
  end

  def build_user_prompt(message, conversation)
    # Include recent conversation history for context
    history = conversation.messages
      .where.not(id: message.id)
      .recent_in_conversation
      .reverse
      .map { |m| "#{m.direction}: #{m.content}" }
      .join("\n")

    if history.present?
      "Previous messages:\n#{history}\n\nNew customer message: #{message.content}"
    else
      "Customer message: #{message.content}"
    end
  end

  def score_confidence(draft_text, business)
    # Simple heuristic: lower confidence if the AI hedged
    hedges = ["i don't know", "i'm not sure", "you may want to call", "i don't have"]
    has_hedge = hedges.any? { |h| draft_text.downcase.include?(h) }
    has_hedge ? 0.5 : 0.9
  end
end
```

### 1.4 Inbound Adapter: Facebook

`app/services/inbound/facebook_adapter.rb`

```ruby
module Inbound
  class FacebookAdapter
    # Parses a Facebook Messenger webhook payload into Conversation + Message records
    def process(business, webhook_payload)
      webhook_payload.dig("entry")&.each do |entry|
        entry.dig("messaging")&.each do |event|
          next unless event["message"] # skip delivery/read receipts

          sender_id = event.dig("sender", "id")
          text = event.dig("message", "text")
          message_id = event.dig("message", "mid")

          next if text.blank?

          conversation = find_or_create_conversation(business, sender_id)
          create_message(conversation, text, message_id)
        end
      end
    end

    private

    def find_or_create_conversation(business, sender_id)
      business.conversations.find_or_create_by!(
        platform: "facebook",
        platform_conversation_id: sender_id
      ) do |conv|
        conv.customer_platform_id = sender_id
        conv.customer_name = fetch_customer_name(business, sender_id)
      end
    end

    def create_message(conversation, text, message_id)
      conversation.messages.find_or_create_by!(platform_message_id: message_id) do |msg|
        msg.direction = :inbound
        msg.content = text
        msg.status = :pending_draft
      end
    end

    def fetch_customer_name(business, sender_id)
      graph = Koala::Facebook::API.new(business.facebook_page_token)
      profile = graph.get_object(sender_id, fields: "first_name,last_name")
      "#{profile['first_name']} #{profile['last_name']}".strip
    rescue Koala::Facebook::ClientError
      "Unknown"
    end
  end
end
```

### 1.5 Outbound Adapters

#### `app/services/outbound/sms_adapter.rb`

Sends AI draft to owner for approval via Twilio SMS:

```ruby
module Outbound
  class SmsAdapter
    def initialize(client: nil)
      @client = client || Twilio::REST::Client.new(
        credentials.twilio_account_sid,
        credentials.twilio_auth_token
      )
    end

    def send_draft(message)
      business = message.business
      conversation = message.conversation

      body = format_draft_sms(
        customer_name: conversation.customer_name,
        platform: conversation.platform,
        customer_message: message.content,
        ai_draft: message.ai_draft
      )

      @client.messages.create(
        from: credentials.twilio_phone_number,
        to: business.notification_address,
        body: body
      )
    end

    private

    def format_draft_sms(customer_name:, platform:, customer_message:, ai_draft:)
      <<~SMS.strip
        New msg from #{customer_name} (#{platform}):
        "#{truncate(customer_message, 200)}"

        Draft reply:
        "#{truncate(ai_draft, 400)}"

        Reply 1 to send, or type your own response.
      SMS
    end

    def truncate(text, max)
      text.length > max ? "#{text[0...max]}..." : text
    end

    def credentials
      Rails.application.credentials
    end
  end
end
```

#### `app/services/outbound/facebook_reply_adapter.rb`

Posts the approved response back to Facebook Messenger:

```ruby
module Outbound
  class FacebookReplyAdapter
    def send_reply(message)
      conversation = message.conversation
      business = conversation.business
      graph = Koala::Facebook::API.new(business.facebook_page_token)

      reply_text = message.owner_response.presence || message.ai_draft

      graph.put_connections(
        "me",
        "messages",
        {
          recipient: { id: conversation.customer_platform_id },
          message: { text: reply_text }
        }
      )

      message.update!(status: :sent)
    end
  end
end
```

### 1.6 Background Jobs

The pipeline — each job enqueues the next on success:

#### `app/jobs/process_webhook_job.rb`

```ruby
class ProcessWebhookJob < ApplicationJob
  queue_as :default

  def perform(business_id, platform, payload)
    business = Business.find(business_id)

    adapter = case platform
              when "facebook" then Inbound::FacebookAdapter.new
              else raise "Unknown platform: #{platform}"
              end

    adapter.process(business, payload)

    # Enqueue draft generation for each new pending message
    business.conversations
      .joins(:messages)
      .merge(Message.where(status: :pending_draft))
      .find_each do |conversation|
        conversation.messages.pending_draft.each do |message|
          DraftResponseJob.perform_later(message.id)
        end
      end
  end
end
```

#### `app/jobs/draft_response_job.rb`

```ruby
class DraftResponseJob < ApplicationJob
  queue_as :default

  def perform(message_id)
    message = Message.find(message_id)
    return unless message.pending_draft?

    Brain.new.handle_inbound(message)

    # message is now pending_approval with ai_draft populated
    SendNotificationJob.perform_later(message.id)
  end
end
```

#### `app/jobs/send_notification_job.rb`

```ruby
class SendNotificationJob < ApplicationJob
  queue_as :default

  def perform(message_id)
    message = Message.find(message_id)
    return unless message.pending_approval?

    adapter = case message.business.notification_channel
              when "sms" then Outbound::SmsAdapter.new
              else raise "Unknown channel: #{message.business.notification_channel}"
              end

    adapter.send_draft(message)

    # Schedule expiration check
    ExpireMessageJob.set(wait: 2.hours).perform_later(message.id)
  end
end
```

#### `app/jobs/post_response_job.rb`

```ruby
class PostResponseJob < ApplicationJob
  queue_as :default

  def perform(message_id)
    message = Message.find(message_id)
    return unless message.approved? || message.edited?

    adapter = case message.conversation.platform
              when "facebook" then Outbound::FacebookReplyAdapter.new
              else raise "Unknown platform: #{message.conversation.platform}"
              end

    adapter.send_reply(message)
  end
end
```

#### `app/jobs/expire_message_job.rb`

```ruby
class ExpireMessageJob < ApplicationJob
  queue_as :default

  def perform(message_id)
    message = Message.find(message_id)
    return unless message.pending_approval?

    message.update!(status: :expired)
  end
end
```

### 1.7 Webhook Controllers

#### `app/controllers/webhooks/facebook_controller.rb`

```ruby
module Webhooks
  class FacebookController < ApplicationController
    skip_before_action :verify_authenticity_token

    # GET /webhooks/facebook — Meta verification challenge
    def verify
      mode = params["hub.mode"]
      token = params["hub.verify_token"]
      challenge = params["hub.challenge"]

      if mode == "subscribe" && token == Rails.application.credentials.facebook_verify_token
        render plain: challenge, status: :ok
      else
        head :forbidden
      end
    end

    # POST /webhooks/facebook — incoming messages
    def create
      unless valid_signature?(request)
        head :unauthorized
        return
      end

      payload = JSON.parse(request.body.read)

      # In Phase 1, route all to the single hardcoded business
      business = Business.first
      ProcessWebhookJob.perform_later(business.id, "facebook", payload)

      head :ok
    end

    private

    def valid_signature?(request)
      signature = request.headers["X-Hub-Signature-256"]
      return false unless signature

      body = request.body.read
      request.body.rewind

      expected = "sha256=" + OpenSSL::HMAC.hexdigest(
        "SHA256",
        Rails.application.credentials.facebook_app_secret,
        body
      )

      ActiveSupport::SecurityUtils.secure_compare(expected, signature)
    end
  end
end
```

#### `app/controllers/webhooks/twilio_controller.rb`

```ruby
module Webhooks
  class TwilioController < ApplicationController
    skip_before_action :verify_authenticity_token

    # POST /webhooks/twilio — owner replies to SMS
    def create
      unless valid_twilio_request?(request)
        head :unauthorized
        return
      end

      from = params["From"]
      body = params["Body"]&.strip

      # Find the business by phone number
      business = Business.find_by(notification_address: from)
      unless business
        head :ok # silently ignore unknown numbers
        return
      end

      # Find most recent pending message for this business
      message = Message.joins(conversation: :business)
        .where(businesses: { id: business.id })
        .where(status: :pending_approval)
        .order(created_at: :desc)
        .first

      unless message
        head :ok
        return
      end

      # "1" = approve as-is, anything else = owner's edited response
      if body == "1"
        message.update!(status: :approved)
      else
        message.update!(status: :edited, owner_response: body)
      end

      PostResponseJob.perform_later(message.id)

      # Respond with empty TwiML
      render xml: "<Response></Response>", content_type: "application/xml"
    end

    private

    def valid_twilio_request?(request)
      validator = Twilio::Security::RequestValidator.new(
        Rails.application.credentials.twilio_auth_token
      )
      validator.validate(
        request.original_url,
        request.POST,
        request.headers["X-Twilio-Signature"]
      )
    end
  end
end
```

### 1.8 Routes (Phase 1)

```ruby
# config/routes.rb
Rails.application.routes.draw do
  # Webhooks
  namespace :webhooks do
    get  "facebook", to: "facebook#verify"
    post "facebook", to: "facebook#create"
    post "twilio",   to: "twilio#create"
  end

  # Admin
  namespace :admin do
    resources :businesses, only: [:index, :show, :edit, :update]
    resources :conversations, only: [:index, :show] do
      resources :messages, only: [:index, :show]
    end
    root to: "businesses#index"
  end

  root to: "admin/businesses#index"  # Phase 1: admin is the only UI
end
```

### 1.9 Admin Panel

Simple DaisyUI-styled views for monitoring. Not customer-facing — just for you to see what's happening.

**Key views:**
- `admin/businesses/index` — list of businesses (just one in Phase 1)
- `admin/businesses/show` — business detail with KB editor (textarea), settings
- `admin/businesses/edit` — edit KB, notification settings
- `admin/conversations/index` — table of conversations with latest message preview
- `admin/conversations/show` — full message thread with status badges, draft vs. final response

**UI components (DaisyUI):**
- `badge` for message status (pending = warning, approved = success, expired = ghost)
- `card` for conversation summaries
- `textarea` for KB editing
- `table` for message logs
- `stat` for dashboard metrics (response rate, avg time, total messages)

Use Turbo Frames for:
- Inline KB editing (edit-in-place on business show page)
- Live message status updates (poll or Turbo Stream)

### 1.10 Seed Data

`db/seeds.rb` — create the initial business for Phase 1:

```ruby
Business.find_or_create_by!(name: "Mom's Mattress Store") do |b|
  b.owner_name = "Mom"
  b.preferred_language = "zh"
  b.notification_channel = "sms"
  b.notification_address = "+14155551234"  # replace with real number
  b.timezone = "America/Los_Angeles"
  b.knowledge_base = <<~KB
    # Mom's Mattress Store
    Mattress and bedding store in Fremont, CA

    ## Location
    1234 Main St, Fremont CA 94536
    Free parking in lot behind building

    ## Hours
    Mon-Sat 10am-7pm
    Sunday 11am-5pm

    ## Products
    Queen mattress sets from $299
    King mattress sets from $399
    Twin mattress sets from $199
    Memory foam pillows $29-59
    Bed frames and headboards available
    Free delivery for orders over $500

    ## Policies
    30-day comfort guarantee on all mattresses
    Cash, card, and financing available
    Se habla espanol

    ## Language
    Owner speaks Mandarin Chinese and English
    Staff speaks English and Spanish
  KB
end
```

### 1.11 Phase 1 Testing

**Model specs** (`spec/models/`):
- Business validations, encryption of facebook_page_token
- Conversation uniqueness index, enum behavior
- Message state transitions, scopes

**Service specs** (`spec/services/`):
- `Brain` — mock the AI provider, verify prompt construction, confidence scoring
- `Inbound::FacebookAdapter` — pass in fixture payloads, verify Conversation/Message creation
- `Outbound::SmsAdapter` — mock Twilio client, verify message formatting
- `Outbound::FacebookReplyAdapter` — mock Koala, verify reply posting

**Job specs** (`spec/jobs/`):
- `ProcessWebhookJob` — verify it calls the adapter and enqueues `DraftResponseJob`
- `DraftResponseJob` → `SendNotificationJob` → `PostResponseJob` chain
- `ExpireMessageJob` — verify it only expires `pending_approval` messages

**Request specs** (`spec/requests/webhooks/`):
- Facebook verification challenge (valid token, invalid token)
- Facebook webhook POST (valid signature, invalid signature, valid payload)
- Twilio webhook POST (approve with "1", edit with custom text, invalid signature)

### 1.12 Phase 1 Deliverable Checklist

- [ ] `rails db:migrate` runs cleanly
- [ ] Seed data creates the test business
- [ ] Facebook webhook verification works
- [ ] Inbound Facebook message creates Conversation + Message
- [ ] Brain drafts a response using the KB
- [ ] Owner receives SMS with draft
- [ ] Owner replies "1" → response posted to Facebook
- [ ] Owner replies with custom text → that text posted instead
- [ ] Message expires after 2 hours if no response
- [ ] Admin panel shows conversations and message flow
- [ ] All specs pass

---

## Phase 2 — Beta: Multi-Business, Onboarding, Learning

**Goal:** 5-10 Bay Area businesses onboarded and using the system.

**What's new:** User auth, multi-tenancy, conversational onboarding wizard, auto-KB from platform crawl, edit learning loop, Google reviews.

### 2.1 Authentication & Multi-Tenancy

- Use Rails 8 authentication generator (`rails g authentication`)
- Creates `User` model with `has_secure_password`, session management, password resets
- Add `business_id` to `User` (1:1 for now)
- Add `role` enum to `User`: `owner`, `admin`
- Scope all data queries by `current_user.business`
- Update Facebook webhook to route by `facebook_page_id` instead of `Business.first`

### 2.2 Onboarding Wizard

**New models:**
- `onboarding_messages` — `business_id`, `role` (user/assistant), `content`, timestamps
- `wizard_interactions` — `business_id`, `business_type`, `question_key`, `action` (answered/skipped/edited), `answer_value`, `ai_prefilled_value`, `dwell_time_ms`, `position`, `total_questions`

**`app/services/onboarding_service.rb`:**
- One system prompt, one endpoint — AI drives the conversation
- Assembles `known_context` from any crawled data
- Uses AI tool calling (`save_business_fact`) to extract facts and update KB in real time
- Completion threshold: KB has business name + hours/schedule + owner confirms "looks good"

**Chat UI:**
- Dedicated route: `GET /onboarding`
- Full-page chat layout using Turbo Frames
- DaisyUI `chat chat-start` / `chat-end` bubble components
- New messages append via Turbo Stream (Solid Cable)
- Mobile-first design (owners will likely use phone)
- "Done" button when owner is satisfied

### 2.3 Signup Flow

1. User signs up (email + password)
2. Creates empty Business record
3. Redirects to platform connection (optional): "Connect your Facebook page?"
4. If connected → crawl page info → prefill KB
5. Redirects to onboarding wizard
6. Wizard fills gaps conversationally
7. Owner confirms → business is active

### 2.4 Platform OAuth + Auto-KB Crawling

- `omniauth-facebook` gem for Facebook OAuth
- After OAuth, store `facebook_page_id` and `facebook_page_token` on Business
- **`CrawlBusinessInfoJob`** runs immediately after OAuth:
  - Uses Koala to pull: page name, address, phone, hours, category, description, about
  - Assembles into markdown KB draft
  - Onboarding wizard sees this as `known_context`

### 2.5 Edit Learning Loop

**`app/services/draft_diff_service.rb`:**

When a message has `status: :edited` (owner changed the AI draft):

```ruby
class DraftDiffService
  def analyze(message)
    return unless message.edited?

    # Ask AI to classify the edit
    classification = ai.draft(
      system: "Classify this edit as 'factual_correction' or 'tone_preference'...",
      prompt: "Original: #{message.ai_draft}\nEdited: #{message.owner_response}"
    )

    if classification.text.include?("factual_correction")
      # Suggest KB update (queue for owner confirmation in Phase 2, auto in Phase 3)
      KbUpdateSuggestion.create!(
        business: message.business,
        original_text: message.ai_draft,
        corrected_text: message.owner_response,
        suggested_kb_change: extract_change(classification)
      )
    end
  end
end
```

New model: `kb_update_suggestions` — tracks proposed KB changes from edits.

### 2.6 Google Business Profile

- New inbound adapter: `Inbound::GoogleReviewAdapter`
- Google Business Profile API for review monitoring
- Same Brain pipeline, same SMS approval flow
- Requires Google OAuth + Business Profile API access

### 2.7 Phase 2 Deliverable Checklist

- [ ] User signup and login working
- [ ] Onboarding wizard generates KB from conversation
- [ ] Facebook OAuth connects business page
- [ ] Auto-KB crawl prefills knowledge base
- [ ] Multiple businesses operate independently
- [ ] Edit learning loop detects factual corrections
- [ ] Google review monitoring and response drafting
- [ ] All new specs pass

---

## Phase 3 — Launch: Billing, WhatsApp, Multi-Language, Instagram

**Goal:** 50+ paying businesses, public launch.

### 3.1 Stripe Billing

- `stripe` gem (or `pay` gem for higher-level abstraction)
- $49/mo subscription per business
- Add to Business model: `stripe_customer_id`, `subscription_status` (enum: trialing, active, past_due, canceled)
- 14-day free trial, then payment required
- **`Webhooks::StripeController`** — handles `invoice.paid`, `invoice.payment_failed`, `customer.subscription.deleted`
- Gate core functionality: webhook processing checks `business.subscription_active?`

### 3.2 WhatsApp Business API

- New outbound adapter: `Outbound::WhatsappAdapter`
- Meta Cloud API (same developer portal as Facebook)
- Template message to initiate → freeform within 24-hour window
- Owner chooses SMS or WhatsApp during onboarding
- `SendNotificationJob` already dispatches by `business.notification_channel`

### 3.3 Multi-Language Support

- Detect inbound message language (AI-based via Brain, or lightweight library)
- Brain system prompt instructs AI to:
  - Draft customer reply in detected language
  - Format owner notification in `business.preferred_language`
- Owner notification includes: customer message (original) + AI draft (in customer's language) + summary in owner's language
- Priority: zh (Mandarin), vi (Vietnamese), es (Spanish)

### 3.4 Instagram Integration

- New inbound adapter: `Inbound::InstagramAdapter`
- Same Meta Graph API (Instagram under Meta umbrella)
- Instagram DM webhooks + comment monitoring
- Same Brain pipeline — already platform-agnostic
- Requires additional Meta App Review permissions

### 3.5 Phase 3 Deliverable Checklist

- [ ] Stripe subscription billing working with trial
- [ ] Past-due / canceled businesses gated from service
- [ ] WhatsApp as alternative notification channel
- [ ] Responses drafted in customer's detected language
- [ ] Owner notifications in their preferred language
- [ ] Instagram DMs and comments monitored
- [ ] Public signup flow end-to-end

---

## Phase 4 — Growth: Dashboard, WeChat, Telegram, Widget

Architecture notes — the adapter pattern handles all of these without structural changes.

### 4.1 Owner Dashboard (Optional Web UI)
- Hotwire-based: Turbo Frames + DaisyUI
- Conversation list, KB editor, response analytics
- Not required for core loop — owners still primarily use SMS/WhatsApp

### 4.2 WeChat Adapter
- `Outbound::WechatAdapter`
- Template message as notification doorbell → 48-hour freeform message window
- Requires Chinese business entity (family connection)
- API docs in Chinese (advantage)

### 4.3 Telegram Adapter
- `Outbound::TelegramAdapter`
- Bot API via @BotFather — simplest integration of all channels
- Owner starts chat with bot, bot sends drafts, owner replies

### 4.4 Embeddable Chat Widget
- Standalone Preact or vanilla JS — separate package
- Embeds on business owner's website
- Feeds into same inbound pipeline via new `Inbound::WidgetAdapter`

### 4.5 Social Account Creation Agent
- Premium $149 one-time service
- Create Facebook Page via API, fill from KB, generate initial posts
- Guide Google verification via SMS walkthrough

---

## Phase 5 — Scale: Regional Channels, Intelligence

### 5.1 Regional Messaging Adapters
- KakaoTalk (`Outbound::KakaoAdapter`) — Alim Talk API, Korean business registration
- Zalo (`Outbound::ZaloAdapter`) — Official Account API, Vietnamese business registration
- LINE (`Outbound::LineAdapter`) — Messaging API

### 5.2 Performance Digests
- Weekly Sidekiq cron job per business
- AI-generated summary: messages handled, response time, top questions, KB gaps
- Sent via owner's notification channel

### 5.3 Market Intelligence
- Aggregated anonymized data across businesses
- Likely separate analytics service
- "What are the top 5 questions nail salons in the Bay Area get?"

---

## Cross-Cutting Concerns

### Security
- **Webhook signatures:** Verify on ALL inbound webhooks (Facebook, Twilio, Stripe). Skip CSRF on webhook endpoints but always validate platform signatures.
- **Credentials:** Rails encrypted credentials for production. `.env` + dotenv for local dev.
- **Encrypted fields:** `facebook_page_token` via Rails 8 `encrypts` macro.
- **Rate limiting:** `rack-attack` gem on all public endpoints.

### Error Handling
- Webhook controllers: `rescue` errors, log them, return 200 (prevent platform retry storms).
- Background jobs: Sidekiq retries with exponential backoff. Dead letter tracking for permanently failed jobs.
- AI failures: If provider times out or errors, mark message as `pending_draft` and retry.

### Logging
- `lograge` for structured request logs.
- Every AI call: provider, model, latency_ms, tokens, cost_cents, confidence.
- Every message state transition: `pending_draft → pending_approval → approved → sent`.
- Business-level metrics: response rate, avg response time, approval vs. edit ratio.

### Testing Strategy
- **Model specs:** Validations, enums, scopes, associations.
- **Service specs:** Brain (mock AI provider), adapters (WebMock for HTTP).
- **Job specs:** Verify each job enqueues the next correctly.
- **Request specs:** Webhook endpoints with real payload fixtures, signature verification.
- **System tests:** Capybara + Selenium for onboarding wizard, admin panel (Phase 2+).
- **VCR cassettes:** Record real API responses, replay in CI.
- **Factories:** FactoryBot for all models, traits for different states.

---

## Implementation Order

```
Foundation  →  Rails init, gems, DB, DaisyUI, RSpec setup
                ↓
Phase 1     →  Models → AI provider → Brain → Facebook webhook →
                SMS adapter → Twilio webhook → Facebook reply →
                Background jobs → Admin panel → Seed data → Tests
                ↓
Phase 2     →  Auth → Signup flow → Onboarding wizard → Facebook OAuth →
                Auto-KB crawl → Edit learning loop → Google reviews → Tests
                ↓
Phase 3     →  Stripe billing → WhatsApp adapter → Language detection →
                Multi-language prompts → Instagram adapter → Tests
                ↓
Phase 4     →  Dashboard → WeChat → Telegram → Chat widget
                ↓
Phase 5     →  KakaoTalk → Zalo → LINE → Digests → Intelligence
```

Each phase ships as a working product. No phase requires future work to function.
