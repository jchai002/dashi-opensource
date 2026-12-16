# Prevent multiple businesses from sharing the same SMS or WhatsApp number.
# Null and empty string values are excluded so businesses without a number aren't constrained.
class AddUniqueIndexOnPhoneNumbers < ActiveRecord::Migration[8.1]
  def change
    add_index :businesses, :sms_number, unique: true, where: "sms_number IS NOT NULL AND sms_number != ''", name: "index_businesses_on_sms_number_unique"
    add_index :businesses, :whatsapp_number, unique: true, where: "whatsapp_number IS NOT NULL AND whatsapp_number != ''", name: "index_businesses_on_whatsapp_number_unique"
  end
end
