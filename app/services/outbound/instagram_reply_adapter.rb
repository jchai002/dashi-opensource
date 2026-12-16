# Posts the approved reply back to Instagram DMs.
# Called by DeliverOutboundReplyJob with the saved approved text.
# Uses graph.instagram.com (Instagram Business Login tokens).
module Outbound
  class InstagramReplyAdapter
    include MetaRetryable

    def deliver_reply(message, text:)
      conversation = message.conversation
      business = conversation.business
      ig_conn = business.instagram_connection

      conn = Faraday.new(url: "https://graph.instagram.com") do |f|
        f.request :json
        f.response :json
      end

      result = conn.post("/v22.0/me/messages") do |req|
        req.headers["Authorization"] = "Bearer #{ig_conn.access_token}"
        req.body = {
          recipient: { id: conversation.customer_platform_id },
          message: { text: text }
        }
      end

      check_ig_delivery_response(result, ig_conn, "reply")["message_id"]
    end
  end
end
