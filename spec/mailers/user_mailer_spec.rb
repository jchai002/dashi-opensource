require "rails_helper"

RSpec.describe UserMailer, type: :mailer do
  describe "#confirmation" do
    let(:user) { create(:user, :email_provider, :unconfirmed) }
    let(:mail) { UserMailer.confirmation(user) }

    it "sends to the user's email" do
      expect(mail.to).to eq([user.email])
    end

    it "has the correct subject" do
      expect(mail.subject).to eq("Confirm your Dashi account")
    end

    it "includes the confirmation link" do
      expect(mail.body.encoded).to include(user.confirmation_token)
    end
  end
end
