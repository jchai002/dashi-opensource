# Creates an optional fictional demo account for local development; never seeds production.
if ENV["SEED_DEMO_DATA"] == "true"
  abort "Demo seeds are disabled in production" if Rails.env.production?

  password = ENV.fetch("DEMO_PASSWORD")
  abort "DEMO_PASSWORD must contain at least 12 characters" if password.length < 12

  User.transaction do
    user = User.find_or_create_by!(email: "owner@example.test") do |record|
      record.assign_attributes(
        name: "Demo Owner", provider: "email", uid: "owner@example.test",
        password: password, password_confirmation: password, confirmed_at: Time.current
      )
    end

    Business.find_or_create_by!(user: user) do |business|
      business.assign_attributes(
        name: "Example Cafe", owner_name: "Demo Owner", preferred_language: "en",
        timezone: "America/Los_Angeles", notifications_enabled: false,
        knowledge_base: "# Example Cafe\n\nA fictional cafe for local development.\n\n## Hours\nMonday–Friday, 9am–5pm.\n"
      )
    end
  end
  puts "Demo account ready: owner@example.test (notifications disabled)."
end
