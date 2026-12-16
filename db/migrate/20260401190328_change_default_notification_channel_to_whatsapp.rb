class ChangeDefaultNotificationChannelToWhatsapp < ActiveRecord::Migration[8.1]
  def change
    change_column_default :businesses, :notification_channel, from: "sms", to: "whatsapp"
  end
end
