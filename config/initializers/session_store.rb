# Keeps web dashboard sessions persistent across browser restarts.
session_days = ENV.fetch("SESSION_EXPIRE_AFTER_DAYS", 30).to_i

Rails.application.config.session_store(
  :cookie_store,
  key: "_dashi_session",
  expire_after: session_days.days,
  httponly: true,
  same_site: :lax,
  secure: Rails.env.production?
)
