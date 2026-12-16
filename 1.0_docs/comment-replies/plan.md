# Comment Replies — Implementation Plan

Dashi monitors DMs and Google reviews today. This adds support for responding to comments on a business's Facebook/Instagram posts — same approve-before-posting flow, reusing the existing pipeline.

---

## Schema Changes (1 migration)

### `conversations` — add 3 columns

| Column | Type | Notes |
|---|---|---|
| `conversation_type` | integer, default 0, not null | enum: `0=direct_message`, `1=comment` |
| `post_platform_id` | string, nullable | Platform post/media ID the comment is on |
| `post_content` | text, nullable | Cached post caption for Brain context |

### `messages` — add 1 column

| Column | Type | Notes |
|---|---|---|
| `parent_platform_id` | string, nullable | Comment ID to reply to via API |

No data migration needed — all existing conversations default to `direct_message`.

---

## New Files (4 adapters)

| File | Purpose |
|---|---|
| `app/services/inbound/facebook_comment_adapter.rb` | Parse `feed` webhook → Conversation + Message |
| `app/services/inbound/instagram_comment_adapter.rb` | Parse `comments` webhook → Conversation + Message |
| `app/services/outbound/facebook_comment_reply_adapter.rb` | `POST /{comment_id}/comments` via Graph API |
| `app/services/outbound/instagram_comment_reply_adapter.rb` | `POST /{comment_id}/replies` via Graph API |

Comment inbound adapters do **not** inherit from `BaseMessagingAdapter` — the webhook payload structure is completely different (`entry[].changes[]` vs `entry[].messaging[]`). They follow the same `find_or_create_by!` idempotency pattern though.

Both inbound adapters must **filter out self-comments** (business replying to its own post) to avoid infinite loops.

---

## Modified Files

| File | Change |
|---|---|
| `app/models/conversation.rb` | Add `enum :conversation_type` |
| `app/models/message.rb` | Update broadcast callbacks to stream comments to `[business, :comments]` |
| `app/controllers/webhooks/meta_controller.rb` | Detect `changes[].field == "feed"` (FB) or `"comments"` (IG), pass `webhook_type: "comment"` |
| `app/jobs/process_webhook_job.rb` | Route `[platform, "comment"]` to comment adapters |
| `app/services/brain.rb` | Add `build_comment_system_prompt`, select it when `conversation.comment?`, include post content in user prompt |
| `app/jobs/post_response_job.rb` | Dispatch to comment reply adapters when `conversation.comment?` |
| `app/jobs/draft_response_job.rb` | Disable auto-reply for comments in Phase 1 |
| Notification adapters (`base_adapter.rb`) | Comment-specific wording: "New comment on your post" vs "New message" |
| `app/controllers/businesses_controller.rb` | Add `@comments` query, exclude comments from `@recent_messages` |
| `app/views/businesses/show.html.erb` | Add Comments tab |
| All 4 locale files | Add `sms.new_comment`, `telegram.new_comment`, UI keys |
| Meta OAuth controller | Add `"feed"` to `subscribed_fields` on page subscription |

---

## Meta Webhook Payload Differences

### Facebook comments (feed webhook, object="page")

```json
{
  "object": "page",
  "entry": [{
    "id": "PAGE_ID",
    "changes": [{
      "field": "feed",
      "value": {
        "item": "comment",
        "verb": "add",
        "comment_id": "123_456",
        "parent_id": "123_789",
        "post_id": "123_000",
        "from": { "id": "USER_ID", "name": "John" },
        "message": "Great post!",
        "created_time": 1234567890
      }
    }]
  }]
}
```

### Instagram comments (comments webhook, object="instagram")

```json
{
  "object": "instagram",
  "entry": [{
    "id": "IG_USER_ID",
    "changes": [{
      "field": "comments",
      "value": {
        "id": "COMMENT_ID",
        "text": "Great post!",
        "from": { "id": "USER_ID", "username": "johndoe" },
        "media": { "id": "MEDIA_ID" }
      }
    }]
  }]
}
```

---

## Brain Prompt Strategy

Comments are **public like reviews** but **conversational like DMs**. The comment system prompt should:

- Keep replies brief (1-2 sentences)
- Match commenter's language
- Be warm, on-brand, not overly promotional
- Never invent facts beyond KB
- Include original post content as context when available

---

## Phased Rollout

### Phase 1 — MVP (Facebook comments only)

Build in this order:

1. Migration (4 columns)
2. Conversation model — add enum
3. `FacebookCommentAdapter` — parse feed webhooks
4. `meta_controller.rb` — detect + route comment webhooks
5. Update page webhook subscription to include `"feed"`
6. `ProcessWebhookJob` — route to comment adapter
7. Brain — comment system prompt + prompt selection
8. `FacebookCommentReplyAdapter` — post replies
9. `PostResponseJob` — dispatch to comment adapter
10. Notification wording — comment-specific i18n
11. Dashboard — Comments tab + `_comment_card` partial
12. Specs alongside each step

Facebook-first because it validates the entire pipeline end-to-end. Instagram is a near-copy in Phase 2.

### Phase 2 — Expand

- Instagram comment support (same pattern, second platform)
- Fetch original post content via Graph API for better Brain context
- Auto-reply settings for comments (separate `auto_reply_facebook_comments` flag)
- Comment threading (reply-to-reply chains)

### Phase 3 — Scale

- Group comments on the same post into one conversation (instead of one-per-comment)
- Bulk approve/reject for high-volume posts
- Spam/rate-limit filtering
- Comment sentiment scoring
