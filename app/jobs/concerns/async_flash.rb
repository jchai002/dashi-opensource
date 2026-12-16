# Provides broadcast_toast for background jobs to send flash-style
# notifications to the user via Turbo Streams. Renders as an
# auto-dismissing DaisyUI alert inside the #async_flash toast container.
#
# Usage:
#   class MyJob < ApplicationJob
#     include AsyncFlash
#     def perform(business_id)
#       # ... do work ...
#       broadcast_toast(business, "Done!", stream: [business, :some_channel])
#     end
#   end
module AsyncFlash
  extend ActiveSupport::Concern

  private

  def broadcast_toast(business, text, type: :success, stream: nil)
    stream ||= business
    Turbo::StreamsChannel.broadcast_append_to(
      stream,
      target: "async_flash",
      html: <<~HTML
        <div class="alert alert-#{type}" data-controller="auto-dismiss">
          <span>#{ERB::Util.html_escape(text)}</span>
        </div>
      HTML
    )
  end
end
