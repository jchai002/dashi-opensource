# Routes shared customer delivery to a platform transport without performing any database writes.
module Outbound
  class ReplyAdapter
    def self.for(message)
      adapter_class(message).new
    end

    def self.adapter_class(message)
      conversation = message.conversation
      case [conversation.platform, conversation.comment?]
      when ["facebook", false] then FacebookReplyAdapter
      when ["instagram", false] then InstagramReplyAdapter
      when ["google", false] then GoogleReplyAdapter
      when ["facebook", true] then FacebookCommentReplyAdapter
      when ["instagram", true] then InstagramCommentReplyAdapter
      else raise ArgumentError, "Unsupported customer reply destination"
      end
    end
  end
end
