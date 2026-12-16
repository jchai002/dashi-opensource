# OpenClaw Research — Potential Integration with Dashi

> Researched 2026-02-18. OpenClaw is moving fast — verify details before acting.

---

## What is OpenClaw?

OpenClaw (formerly Clawdbot → Moltbot → OpenClaw) is a self-hosted, open-source autonomous AI agent that connects LLMs to messaging platforms and local system tools. Created by Peter Steinberger (Austrian engineer, now acqui-hired by OpenAI as of Feb 15, 2026). Project moving to an open-source foundation (governance TBD).

- **Stack:** Node.js 22+ / TypeScript, MIT licensed
- **GitHub:** 207K+ stars, 35K+ forks, 600+ contributors (~3 months old)
- **npm:** `openclaw`, SDK at `@clawdbot/sdk`
- **Docs:** https://docs.openclaw.ai/
- **Architecture:** Single Node.js gateway process on port 18789 (WebSocket + HTTP + Control UI multiplexed). "Hub-and-spoke" model with a Brain (LLM orchestration) and Hands (execution environment).

---

## Core Capabilities

**Messaging channels (built-in):** WhatsApp, Telegram, WeChat, Zalo, Signal, Slack, Discord, Google Chat, iMessage, Microsoft Teams, Matrix, BlueBubbles, WebChat, and more.

**Agent capabilities:** File read/write, shell commands (sandboxed), browser automation (Playwright), email management, calendar management, voice support, online purchases, flight check-ins.

**Extensibility:**
- AgentSkills format (SKILL.md with YAML frontmatter) — 5,705+ community skills on ClawHub
- 4 plugin types: Channel, Tool, Provider, Memory
- Plugin loader scans workspace `package.json` for `openclaw.extensions` field
- Skill scaffolding: `npx clawdbot-skill init my-skill`

**LLM providers:** Claude (recommended), GPT-4o, DeepSeek V3, KIMI K2.5, local models via Ollama/LM Studio/vLLM. Auto-discovers local models.

**API:** OpenAI-compatible REST API + custom endpoints + webhooks.

---

## Security Concerns (Important)

OpenClaw has drawn significant scrutiny from cybersecurity researchers:

- **Prompt injection:** Malicious instructions in emails/docs/web pages can trick the LLM into executing unintended actions. Researchers demonstrated extracting private keys via email prompt injection.
- **Data leakage:** Sensitive data can leak across sessions and channels.
- **Exposed instances:** 30,000+ OpenClaw instances found exposed on the internet due to misconfigured reverse proxies (localhost connections trusted without auth by default).
- **"Lethal Trifecta":** Access to private data + ability to communicate externally + access to untrusted content = dangerous attack surface.
- **Malware:** Infostealers specifically targeting OpenClaw config files and gateway tokens have been documented.

Advisories published by CrowdStrike, Kaspersky, Cisco, Sophos, Trend Micro, and Jamf.

---

## Integration Opportunities for Dashi

### 1. Messaging Channel Gateway (Phase 3+)

**Problem:** Dashi's roadmap has 6+ outbound adapters to build from scratch (SMS, WhatsApp, WeChat, Telegram, KakaoTalk, Zalo, LINE). Each requires separate API integration, business verification, and ongoing maintenance.

**OpenClaw solution:** Use OpenClaw as a messaging gateway. Dashi's `SendNotificationJob` calls OpenClaw's API to deliver drafts through whatever channel the owner uses. One integration point replaces 6+.

### 2. Browser Automation for Content Bridge (Phase 4)

**Problem:** RED → Facebook/Instagram content bridge requires fetching a Xiaohongshu page, extracting text + images, rewriting for English audiences.

**OpenClaw solution:** Playwright-based browser automation. Navigate to URL, extract content, return structured data. No need to build scraping infrastructure.

### 3. Social Account Creation Agent (Phase 4)

**Problem:** $149 "Launch Package" — create Facebook Page from KB, generate posts, guide Google verification. This is multi-step browser automation.

**OpenClaw solution:** Build as an OpenClaw skill that navigates Facebook's page creation flow, fills fields from KB, and reports back.

### 4. Dashi as an OpenClaw Skill (Distribution)

Publish a Dashi skill on ClawHub (5,700+ skills). OpenClaw users who are SMB owners install the skill and get customer response pipeline through their existing messaging app. Low-cost distribution channel to 200K+ users.

### 5. Richer Owner Interactions (Phase 2+)

**Problem:** Current owner flow is "reply 1 to approve, or type your own." Roadmap has "Smarter Owner Reply Handling" in Phase 2.

**OpenClaw solution:** Owner interacts with a conversational agent that can:
- Summarize today's pending messages
- Re-send context on request
- Accept voice messages as replies
- Handle temporary KB notes ("close early today")

### 6. Proactive Customer Outreach (New Use Case)

OpenClaw's scheduling + messaging could let Dashi proactively reach out to past customers with promotions or follow-ups. Owner approves via the same SMS flow.

### 7. Multi-Platform Review Scraping (Phase 3)

Yelp restricts API access for posting responses. OpenClaw's browser automation could monitor reviews on platforms without APIs, surfacing them in Dashi's admin panel.

### 8. Competitor Price Monitoring (New Use Case)

An OpenClaw skill could periodically browse competitor business pages, extract pricing/services, and summarize changes. "Your competitor raised gel manicure to $40 — yours is $35."

### 9. Automated Appointment Booking (New Use Case)

For service businesses (nail salons, hair salons), OpenClaw's calendar integration + messaging could enable AI-driven appointment scheduling directly in the customer chat flow.

---

## Integration Strategy: Isolated Sidecar (Not In the Monolith)

**Decision:** OpenClaw runs as a fully isolated Docker container. It never touches Dashi's database, credentials, or internal network directly. Dashi talks to it over a minimal HTTP API through an internal Docker network. If OpenClaw gets compromised, the blast radius is contained.

### Architecture

```
┌─────────────────────────────────────────────────────┐
│                   Docker Compose                     │
│                                                      │
│  ┌──────────────────────┐    ┌────────────────────┐ │
│  │   dashi-rails         │    │  dashi-openclaw    │ │
│  │                       │    │                    │ │
│  │  Rails 8 + Sidekiq    │    │  OpenClaw Gateway  │ │
│  │  Postgres             │    │  Node.js 22        │ │
│  │  All business logic   │    │  Port 18789        │ │
│  │                       │    │                    │ │
│  │  Owns:                │    │  Owns:             │ │
│  │  - Business data      │    │  - Messaging       │ │
│  │  - KB                 │    │    channels         │ │
│  │  - Conversations      │    │  - Browser         │ │
│  │  - AI drafting        │    │    automation       │ │
│  │  - Owner approval     │    │  - Web scraping    │ │
│  │  - Billing            │    │                    │ │
│  └──────────┬───────────┘    └────────┬───────────┘ │
│             │                         │              │
│             │   Internal Docker net   │              │
│             │   (not exposed to host) │              │
│             └────────────────────────┘              │
│                                                      │
│  OpenClaw has NO access to:                          │
│  - Postgres                                          │
│  - Rails credentials / master.key                    │
│  - Facebook/Google/Twilio API tokens                 │
│  - Any Dashi volume mounts                           │
└─────────────────────────────────────────────────────┘
```

### Security Boundaries

| Principle | Implementation |
|-----------|---------------|
| Network isolation | OpenClaw on internal Docker network only. No port binding to host. Only `dashi-rails` can reach it. |
| No shared storage | Separate volumes. OpenClaw cannot read Dashi's filesystem, DB, or credentials. |
| No direct API tokens | Dashi never passes Facebook/Twilio/Stripe tokens to OpenClaw. OpenClaw only gets its own messaging channel credentials (WhatsApp Business token, Telegram bot token, etc.). |
| Minimal data exposure | Dashi sends only the draft text + recipient address. No customer names, conversation history, or business metadata. |
| Auth on the boundary | OpenClaw Gateway token required on every request. Rotated regularly. |
| Kill switch | If OpenClaw is compromised, `docker stop dashi-openclaw` and Dashi falls back to direct adapters (Twilio SMS still works without OpenClaw). |
| No outbound internet for agent tasks | OpenClaw's shell/file tools disabled in config. Only messaging channel plugins and browser automation enabled. |

### Docker Compose Setup

```yaml
# docker-compose.yml (Phase 3+ addition)
services:
  rails:
    build: .
    depends_on: [postgres, redis]
    environment:
      OPENCLAW_URL: "http://openclaw:18789"
      OPENCLAW_TOKEN: "${OPENCLAW_GATEWAY_TOKEN}"
    networks: [dashi-internal, default]

  openclaw:
    image: openclaw/openclaw:latest
    # No ports exposed to host — only reachable from dashi-internal network
    environment:
      OPENCLAW_GATEWAY_TOKEN: "${OPENCLAW_GATEWAY_TOKEN}"
      # Only enable the specific channel plugins needed
      OPENCLAW_ENABLED_PLUGINS: "whatsapp,telegram,wechat,browser"
      # Disable dangerous capabilities
      OPENCLAW_DISABLE_SHELL: "true"
      OPENCLAW_DISABLE_FILE_ACCESS: "true"
    volumes:
      - openclaw-data:/data  # Separate volume, no access to rails volumes
    networks: [dashi-internal]
    restart: unless-stopped
    # Resource limits — prevent runaway processes
    deploy:
      resources:
        limits:
          memory: 512M
          cpus: "0.5"

  postgres:
    image: postgres:17
    # ... existing config

networks:
  dashi-internal:
    internal: true  # No external access

volumes:
  openclaw-data:
```

### How Dashi Talks to OpenClaw

Dashi calls OpenClaw through a single adapter. OpenClaw is just another outbound service like Twilio.

```ruby
# app/services/outbound/openclaw_gateway.rb
module Outbound
  class OpenclawGateway
    SUPPORTED_CHANNELS = %w[whatsapp telegram wechat zalo kakaotalk line].freeze

    def initialize
      @conn = Faraday.new(url: ENV["OPENCLAW_URL"]) do |f|
        f.request :json
        f.response :json
        f.request :retry, max: 2, interval: 0.5
        f.options.timeout = 10
      end
    end

    def self.supports?(channel)
      SUPPORTED_CHANNELS.include?(channel)
    end

    # Send a message through OpenClaw's messaging channels.
    # Only sends the draft text and recipient — no business data leaks.
    def send_message(channel:, recipient:, body:)
      response = @conn.post("/tools/invoke") do |req|
        req.headers["Authorization"] = "Bearer #{ENV['OPENCLAW_TOKEN']}"
        req.body = {
          tool: "send-#{channel}",
          params: { to: recipient, body: body }
        }
      end

      unless response.success?
        raise OpenclawError, "OpenClaw returned #{response.status}: #{response.body}"
      end

      response.body
    end

    # Browser automation for content extraction (Phase 4).
    # Returns extracted text + image URLs from a public page.
    def extract_page_content(url:)
      response = @conn.post("/tools/invoke") do |req|
        req.headers["Authorization"] = "Bearer #{ENV['OPENCLAW_TOKEN']}"
        req.body = {
          tool: "browser-extract",
          params: { url: url, extract: "text,images" }
        }
      end

      response.body
    end

    class OpenclawError < StandardError; end
  end
end
```

### How SendNotificationJob Routes

```ruby
# app/jobs/send_notification_job.rb
class SendNotificationJob < ApplicationJob
  def perform(message_id)
    message = Message.find(message_id)
    business = message.conversation.business
    channel = business.notification_channel

    if channel == "sms"
      # Direct — no OpenClaw needed, Twilio is simple
      Outbound::SmsAdapter.new.send_notification(business, message)
    elsif Outbound::OpenclawGateway.supports?(channel)
      # Route through OpenClaw sidecar
      Outbound::OpenclawGateway.new.send_message(
        channel: channel,
        recipient: business.notification_address,
        body: format_draft(business, message)
      )
    else
      raise "Unsupported notification channel: #{channel}"
    end
  end
end
```

### Fallback Strategy

If OpenClaw is down or compromised, Dashi degrades gracefully:

```ruby
# In SendNotificationJob
def perform(message_id)
  # ... channel routing ...
rescue Outbound::OpenclawGateway::OpenclawError, Faraday::Error => e
  Rails.logger.error("OpenClaw failed: #{e.message}")

  # Fallback: send via SMS (Twilio) with a note
  if business.notification_address.present?
    Outbound::SmsAdapter.new.send_notification(business, message)
  end

  # Alert admin
  AdminAlertJob.perform_later("OpenClaw sidecar down: #{e.message}")
end
```

### Health Check

```ruby
# app/services/outbound/openclaw_gateway.rb
def healthy?
  response = @conn.get("/health")
  response.success?
rescue Faraday::Error
  false
end

# Called from a scheduled job or admin dashboard
# If unhealthy for 5+ minutes, alert and auto-fallback to SMS-only mode
```

---

## Recommendation

| Phase | Use OpenClaw? | Why |
|-------|--------------|-----|
| Phase 1-2 | No | Keep it simple. Twilio SMS is trivial. Don't add complexity. |
| Phase 3 (WhatsApp) | Evaluate | Adding the sidecar for just WhatsApp may be overkill — Meta Cloud API is well-documented. Consider if you're about to add 2+ more channels soon. |
| Phase 4 (content bridge, social creation, WeChat, Telegram) | Strong yes | This is where the sidecar pays off. Multiple channels + browser automation in one container instead of building each from scratch. |
| ClawHub skill | Yes, when stable | Low cost to publish, exposure to 200K+ users. Do it once product is solid. |

**Trigger to adopt:** When you need your 3rd messaging channel beyond SMS. At that point, one sidecar container is cheaper than maintaining 3+ separate API integrations.

**Key risks:**
- Project governance uncertain (creator joined OpenAI, foundation not formed yet)
- Security track record is poor — the isolated sidecar strategy mitigates this
- If OpenClaw stalls, you'd need to fork or rip it out — but the adapter pattern means only `OpenclawGateway` changes, not your pipeline

---

## Ruby SDK Status (Researched 2026-02-18)

**No official Ruby SDK exists.** No SDK needed either — OpenClaw exposes an OpenAI-compatible HTTP API. Dashi talks to it via plain Faraday over the internal Docker network. See the `OpenclawGateway` code above.

One community gem exists (`collavre_openclaw`, 640 downloads, AGPL, Collavre-specific) — do not use.

---

## References

- GitHub: https://github.com/openclaw/openclaw
- Docs: https://docs.openclaw.ai/
- npm: https://www.npmjs.com/package/openclaw
- SDK: `@clawdbot/sdk`
- ClawHub (skill marketplace): https://clawHub.openclaw.ai/
- CrowdStrike advisory: https://www.crowdstrike.com/en-us/blog/what-security-teams-need-to-know-about-openclaw-ai-super-agent/
- Cisco advisory: https://blogs.cisco.com/ai/personal-ai-agents-like-openclaw-are-a-security-nightmare
- TechCrunch (acqui-hire): https://techcrunch.com/2026/02/15/openclaw-creator-peter-steinberger-joins-openai/
