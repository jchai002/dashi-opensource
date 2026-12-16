# Rake tasks for Telegram Bot API setup.
# Run `rails telegram:set_webhook` after deploy to register the webhook URL.
namespace :telegram do
  desc "Register Telegram bot webhook URL with the Bot API"
  task set_webhook: :environment do
    token = ENV.fetch("TELEGRAM_BOT_TOKEN")
    app_url = ENV.fetch("APP_HOST")
    webhook_url = "#{app_url}/webhooks/telegram"
    secret = ENV["TELEGRAM_WEBHOOK_SECRET"]

    uri = URI("https://api.telegram.org/bot#{token}/setWebhook")
    params = {
      url: webhook_url,
      allowed_updates: '["message","callback_query"]'
    }
    params[:secret_token] = secret if secret.present?

    response = Net::HTTP.post_form(uri, params)
    data = JSON.parse(response.body)

    if data["ok"]
      puts "Webhook set: #{webhook_url}"
      puts "Description: #{data["description"]}"
    else
      puts "Failed: #{data["description"]}"
      exit 1
    end
  end

  desc "Remove Telegram bot webhook"
  task remove_webhook: :environment do
    token = ENV.fetch("TELEGRAM_BOT_TOKEN")
    uri = URI("https://api.telegram.org/bot#{token}/deleteWebhook")
    response = Net::HTTP.post_form(uri, {})
    data = JSON.parse(response.body)
    puts data["ok"] ? "Webhook removed." : "Failed: #{data["description"]}"
  end

  desc "Show current webhook info"
  task webhook_info: :environment do
    token = ENV.fetch("TELEGRAM_BOT_TOKEN")
    uri = URI("https://api.telegram.org/bot#{token}/getWebhookInfo")
    response = Net::HTTP.get_response(uri)
    data = JSON.parse(response.body)
    puts JSON.pretty_generate(data["result"])
  end
end
