# Posts the approved reply as a comment reply on Facebook via the Graph API.
# Called by DeliverOutboundReplyJob for Facebook comment conversations.
# API: POST /{comment_id}/comments with message parameter.
module Outbound
  class FacebookCommentReplyAdapter
    include MetaRetryable

    def deliver_reply(message, text:)
      conversation = message.conversation
      business = conversation.business
      fb_conn = business.monitored_facebook_connection
      comment_id = message.parent_platform_id || conversation.platform_conversation_id

      with_koala_delivery(fb_conn) do
        graph = Koala::Facebook::API.new(fb_conn.access_token)
        graph.put_comment(comment_id, text)&.fetch("id", nil)
      end
    end
  end
end
