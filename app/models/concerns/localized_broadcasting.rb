# Sets the correct I18n locale when rendering Turbo broadcast partials.
#
# Turbo broadcasts run in after_commit callbacks where I18n.locale defaults
# to :en. This concern provides broadcast_in_locale which wraps broadcasts
# in I18n.with_locale(business.owner_locale) so partials render in the
# business owner's preferred language.
#
# Usage:
#   include LocalizedBroadcasting
#   def broadcast_something
#     broadcast_in_locale { Turbo::StreamsChannel.broadcast_replace_to(...) }
#   end
module LocalizedBroadcasting
  extend ActiveSupport::Concern

  private

  # Wraps a block in the business owner's preferred locale.
  def broadcast_in_locale(&block)
    I18n.with_locale(broadcast_locale, &block)
  end

  # Returns the locale for broadcasts. Models can override this if the
  # business association is accessed differently (e.g. through: :cross_post).
  def broadcast_locale
    biz = respond_to?(:business) ? business : nil
    biz&.owner_locale || I18n.default_locale
  end
end
