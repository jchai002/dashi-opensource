# Dashi — Monetization Plan

This doc defines the first pricing and usage model for launch. The goal is to keep packaging simple for immigrant-owned SMBs while protecting Dashi from expensive content-generation usage.

## Positioning

Dashi has two different value/cost profiles:

- **Inbox automation:** AI responses for DMs, comments, and reviews are frequent, sticky, and comparatively cheap.
- **Content automation:** original post creation and cross-post generation are higher-value, higher-cost creative actions.

Pricing should separate these as usage meters, but customer-facing copy should stay simple.

## Launch Tiers

### Free

For owners trying Dashi with real work but limited volume.

- **50 AI inbox responses per month**
- **5 AI content actions per month**
- Account required
- Admin bypass available for demos/support

### Pro

For active businesses using Dashi as an operating tool.

- **Unlimited AI inbox responses**
- **100 AI content actions per month**
- Full publishing tools
- Billing required after trial/grace period

Public marketing may say "unlimited" for inbox responses, but the app should still enforce an internal fair-use guard to catch abuse or runaway integrations.

## Admin Controls

Admins must be able to adjust usage limits per business account from the admin panel.

Admin-editable fields:

- AI inbox response monthly limit
- AI content action monthly limit
- Internal fair-use threshold for Pro inbox responses, or an explicit unlimited/fair-use override
- Extra/manual content actions granted for support, demos, refunds, or custom deals
- Plan tier and subscription status

The admin business show page should display:

- Current plan/tier
- Current billing period
- AI inbox responses used / limit
- AI content actions used / limit
- Remaining inbox responses and content actions
- Recent usage events by category

Admin overrides should be explicit and auditable. Avoid hiding overrides inside generic plan names.

## Usage Definitions

### AI Inbox Response

One AI-generated draft or auto-response for a customer-facing interaction.

Counts toward the inbox response meter:

- Facebook/Instagram DM drafts
- Facebook/Instagram comment drafts
- Google review drafts
- Revisions of an existing inbox draft

Does not count toward this meter:

- Owner assistant/admin messages
- Onboarding assistant messages
- Knowledge-base extraction jobs
- Generated post creation
- Cross-post generation

### AI Content Action

One creative content-generation action.

Counts toward the content action meter:

- Original generated post creation
- Regenerating a post from owner feedback
- Cross-post generation/adaptation to another platform
- Content Bridge adaptation when it creates a new platform-ready post

For launch, every content action costs **1 content action**, regardless of whether it is original post creation or cross-posting. This is intentionally simple.

Future option: make original post creation cost 1 credit and cross-posting cost 0.25-0.5 credits if usage data shows cross-posts are much cheaper.

## Why This Model

- Free users get enough value to understand the product: 50 replies and 5 content actions is a real trial, not a toy.
- Pro is easy to explain: unlimited inbox replies plus 100 monthly content actions.
- Replies are treated as retention. Owners should not hesitate before answering a customer.
- Content actions are treated as monetization. Owners understand a monthly post quota better than token limits.
- Cross-posting shares the same bucket at launch to avoid confusing users with multiple creative quotas.

## Internal Guardrails

Even when Pro says "unlimited" inbox responses, keep safety limits internally:

- Soft fair-use threshold, e.g. 2,000-5,000 inbox AI responses per business per month.
- Alert admins when a business approaches the fair-use threshold.
- Allow admin override for trusted customers, demos, and high-value accounts.
- Track channel delivery costs separately for SMS/WhatsApp notifications.

Content actions should be hard-limited by plan unless an admin grants extra credits.

## Billing And Enforcement Notes

Plan-aware usage tracking is implemented around the launch AI entry points.

This replaces the old simple `daily_ai_limit` model. The new limit system is monthly, category-aware, and admin-adjustable per account.

Implemented fields:

- `monthly_ai_inbox_responses_used`
- `monthly_ai_content_actions_used`
- `monthly_ai_inbox_responses_limit`
- `monthly_ai_content_actions_limit`
- `monthly_ai_content_actions_extra`
- `ai_inbox_fair_use_limit`
- `ai_inbox_fair_use_override`
- `plan_tier`
- `subscription_status`
- `trial_ends_at`
- `billing_period_started_at`
- `billing_period_ends_at`

Usage is tracked with persisted `billing_usage_events` instead of denormalized monthly counters. The important behavior is that limits can be checked before starting expensive jobs.

Recommended usage event categories:

- `inbox_response`
- `content_action`
- `owner_assistant`
- `onboarding`
- `kb_extraction`
- `admin`

Only `inbox_response` and `content_action` should count toward launch customer-facing limits.

## Legacy Limit Replacement Audit

This is a structural change to admin limits and usage tracking. During implementation, thoroughly audit and remove or migrate vestigial daily-limit behavior so old and new meters do not conflict.

Known current surfaces to review:

- `businesses.daily_ai_limit` database column and any future migration/deprecation path
- `Business#daily_ai_remaining`
- `AI::RateLimiter`
- `AIUsageLog.today_for`
- `BusinessDashboard` daily remaining display
- Admin dashboard/business pages that show or edit `daily_ai_limit`
- `Admin::BusinessesController` strong params for `daily_ai_limit`
- `BulkReplyReviewsJob` daily remaining checks
- Specs around daily AI remaining/rate limiting
- Docs that still describe per-business daily AI limits

The replacement should make limit checks category-aware:

- Inbox generation checks the monthly inbox response allowance.
- Generated post creation, regeneration, cross-post generation, and Content Bridge adaptation check the monthly content action allowance.
- Owner assistant, onboarding, KB extraction, and admin/internal AI work should be tracked for cost visibility but should not consume customer-facing launch quotas unless explicitly changed later.

## Gating Behavior

### Inbox Limit Reached

Free users:

- Stop generating new AI inbox drafts.
- Show an upgrade prompt.
- Keep inbound messages visible so the owner can reply manually.

Pro users:

- Continue normally unless internal fair-use guard is exceeded.
- If fair-use guard is exceeded, notify admin first before blocking the business.

### Content Limit Reached

Free and Pro users:

- Block new content-generation jobs before AI/rendering work starts.
- Show remaining quota and upgrade/add-credit path.
- Preserve uploaded media and drafts.

## Product Copy

### Free

Try Dashi with 50 AI replies and 5 AI content actions per month.

### Pro

Unlimited AI replies, 100 AI content actions per month, and full publishing tools.

## Open Decisions

- Exact Pro price.
- Whether to offer add-on content action packs.
- Whether regenerated posts should always count, or whether failed generations/regenerations should be refunded.
- Exact internal fair-use threshold for Pro inbox responses.
- Whether SMS/WhatsApp notification costs are bundled, capped, or passed through at high usage.
- Real Stripe product, Pro recurring price, webhook signing secret, and production secret key.

## Implemented Baseline

- Plan and subscription fields on `Business`.
- `BillingUsageEvent` records for monthly usage tracking.
- Admin-panel controls for per-business inbox response and content action limits.
- Admin-panel usage inspection by billing period and usage category.
- Monthly category-aware limit checks replacing the old daily limit flow.
- Legacy daily-limit code/spec cleanup across active app and test paths.
- Limit checks before `Brain` drafts inbox responses.
- Limit checks before generated post creation, regeneration, cross-post generation, and Content Bridge adaptation.
- Owner-facing billing and usage display.
- Upgrade CTA states for free users who hit limits.
- Stripe Checkout and Stripe webhook scaffolding.

## Remaining Setup

- Create the real Stripe Pro product and recurring price.
- Replace dummy Stripe env values with real Stripe account values.
- Register `/webhooks/stripe` in Stripe and set the real webhook signing secret.
- Decide exact Pro price and any add-on content action packs.
