# Posts the approved reply back to Facebook Messenger via the Graph API.
# Called by DeliverOutboundReplyJob with the saved approved text.
# Gets the Page token from the business's Facebook PlatformConnection.
module Outbound
  class FacebookReplyAdapter
    include MetaRetryable

    def deliver_reply(message, text:)
      conversation = message.conversation
      business = conversation.business
      fb_conn = business.monitored_facebook_connection

      with_koala_delivery(fb_conn) do
        graph = Koala::Facebook::API.new(fb_conn.access_token)
        Rails.logger.info "[FacebookReplyAdapter] Sending to recipient=#{conversation.customer_platform_id}, page=#{fb_conn.platform_asset_id}, msg_id=#{message.id}"
        result = graph.put_connections(
          "me",
          "messages",
          {
            recipient: { id: conversation.customer_platform_id },
            message: { text: text }
          }
        )
        Rails.logger.info "[FacebookReplyAdapter] Success: #{result.inspect}"
        result&.fetch("message_id", nil)
      end
    end
  end
end
