# Supplies the configured sender and shared layout for all outgoing application mail.
class ApplicationMailer < ActionMailer::Base
  default from: ENV.fetch("MAIL_FROM", "noreply@example.test")
  layout "mailer"
end
