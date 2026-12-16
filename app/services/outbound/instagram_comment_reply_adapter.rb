# Posts the approved reply as a comment reply on Instagram via the Graph API.
# Called by DeliverOutboundReplyJob for Instagram comment conversations.
# API: POST /{comment_id}/replies with message parameter.
module Outbound
  class InstagramCommentReplyAdapter
    include MetaRetryable

    def deliver_reply(message, text:)
      conversation = message.conversation
      business = conversation.business
      ig_conn = business.instagram_connection
      comment_id = message.parent_platform_id || conversation.platform_conversation_id

      conn = Faraday.new(url: "https://graph.instagram.com") do |f|
        f.request :json
        f.response :json
      end

      result = conn.post("/v22.0/#{comment_id}/replies") do |req|
        req.headers["Authorization"] = "Bearer #{ig_conn.access_token}"
        req.body = { message: text }
      end

      check_ig_delivery_response(result, ig_conn, "comment reply")["id"]
    end
  end
end
