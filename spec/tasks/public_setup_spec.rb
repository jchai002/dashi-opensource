# Checks that public seeds and demo tasks cannot recreate shared credentials or privileged accounts.
require "rails_helper"
require "rake"

RSpec.describe "Public demo setup" do
  around do |example|
    keys = %w[SEED_DEMO_DATA DEMO_PASSWORD NAME SLUG HOST]
    saved = keys.to_h { |key| [key, ENV[key]] }
    keys.each { |key| ENV.delete(key) }
    example.run
  ensure
    saved.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  before do
    ENV["DEMO_PASSWORD"] = SecureRandom.hex(16)
  end

  def load_seeds
    load Rails.root.join("db/seeds.rb")
  end

  describe "seeds" do
    it "does not create accounts unless explicitly enabled" do
      expect { load_seeds }.not_to change(User, :count)
    end

    it "creates one fictional non-admin account with notifications disabled and is repeatable" do
      ENV["SEED_DEMO_DATA"] = "true"
      expect { 2.times { load_seeds } }.to change(User, :count).by(1).and change(Business, :count).by(1)
      user = User.find_by!(email: "owner@example.test")
      expect(user).not_to be_admin
      expect(user.authenticate(ENV.fetch("DEMO_PASSWORD"))).to eq(user)
      expect(user.business.notifications_enabled?).to be(false)
    end

    it "refuses production demo seeding before writing any records" do
      ENV["SEED_DEMO_DATA"] = "true"
      allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new("production"))
      expect(User).not_to receive(:transaction)
      expect { load_seeds }.to raise_error(SystemExit)
    end

    it "requires a password before creating any records" do
      ENV["SEED_DEMO_DATA"] = "true"
      ENV.delete("DEMO_PASSWORD")
      expect(User).not_to receive(:transaction)
      expect { load_seeds }.to raise_error(KeyError)
    end

    it "refuses short passwords" do
      ENV["SEED_DEMO_DATA"] = "true"
      ENV["DEMO_PASSWORD"] = "short"
      expect(User).not_to receive(:transaction)
      expect { load_seeds }.to raise_error(SystemExit)
    end
  end

  describe "demo tasks" do
    before(:all) do
      Rake::Task.define_task(:environment)
      load Rails.root.join("lib/tasks/demo.rake")
    end

    before do
      ENV["NAME"] = "Example Cafe"
      ENV["SLUG"] = "example-cafe"
      ENV["HOST"] = "app.example.test"
      Rake::Task["demo:account"].reenable
      Rake::Task["demo:sheet"].reenable
    end

    it "creates a non-admin account without logging the supplied password" do
      expect { Rake::Task["demo:account"].invoke }.to output(/Account ready/).to_stdout
      user = User.find_by!(email: "example-cafe@example.test")
      expect(user).not_to be_admin
      expect(user.authenticate(ENV.fetch("DEMO_PASSWORD"))).to eq(user)
      expect(user.business.notifications_enabled?).to be(false)
    end

    it "does not print a supplied password" do
      expect { Rake::Task["demo:account"].invoke }.not_to output(/#{ENV.fetch("DEMO_PASSWORD")}/).to_stdout
    end

    it "refuses to create an account without a supplied password" do
      ENV.delete("DEMO_PASSWORD")
      expect(User).not_to receive(:create!)
      expect { Rake::Task["demo:account"].invoke }.to raise_error(KeyError)
    end

    it "does not claim an existing account accepts a different password" do
      create(:user, :email_provider, email: "example-cafe@example.test")
      expect { Rake::Task["demo:account"].invoke }.to raise_error(SystemExit)
    end

    it "refuses a demo sheet when the supplied password does not match" do
      create(:user, :email_provider, email: "example-cafe@example.test")
      expect(File).not_to receive(:write)
      expect { Rake::Task["demo:sheet"].invoke }.to raise_error(SystemExit)
    end
  end
end
