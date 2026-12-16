source "https://rubygems.org"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.2"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"
# Use postgresql as the database for Active Record
gem "pg", "~> 1.1"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"
# Use Tailwind CSS [https://github.com/rails/tailwindcss-rails]
gem "tailwindcss-rails"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
gem "bcrypt", "~> 3.1.22"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Use the database-backed adapters for Rails.cache, Active Job, and Action Cable
gem "solid_cache"
gem "solid_queue"
gem "solid_cable"

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Deploy this application anywhere as a Docker container [https://kamal-deploy.org]
gem "kamal", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
gem "image_processing", "~> 1.2"

# S3-compatible object storage (GCS now, Hetzner later)
gem "aws-sdk-s3", require: false

# AI & External Services
gem "ruby-anthropic"             # Claude API
gem "twilio-ruby"                # Twilio SMS
gem "koala"                      # Facebook Graph API
gem "stripe"                     # Stripe Checkout + subscription webhooks

# Background Jobs
# gem "sidekiq"  # not needed for now, will use this instead of solid que if app grows

# Auth (social sign-in)
gem "jwt"
gem "omniauth-google-oauth2"
gem "omniauth-rails_csrf_protection"

# Markdown
gem "redcarpet"                  # Markdown → HTML rendering

# Document text extraction
gem "pdf-reader"                 # Extract text from uploaded PDFs
gem "docx"                       # Extract text from .docx files
gem "roo"                        # Extract data from .xlsx / .xls spreadsheets

# Security
gem "rack-attack"                # Rate limiting

# Logging
gem "lograge"                    # Structured logging

# Opt-in tracing for requests, Active Job (including Solid Queue), and outbound HTTP.
gem "opentelemetry-sdk", require: false
gem "opentelemetry-exporter-otlp", require: false
gem "opentelemetry-instrumentation-rack", require: false
gem "opentelemetry-instrumentation-action_pack", require: false
gem "opentelemetry-instrumentation-active_job", require: false
gem "opentelemetry-instrumentation-net_http", require: false

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false

  # Testing
  gem "rspec-rails"
  gem "factory_bot_rails"
  gem "faker"
  gem "dotenv-rails"
end

group :test do
  gem "shoulda-matchers"
  gem "webmock"
  gem "vcr"
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"

  # Generate and update Dockerfiles for Rails
  gem "dockerfile-rails", ">= 1.7"
end

gem "rails-i18n", "~> 8.1"

gem "rqrcode", "~> 3.2"

gem "chronic", "~> 0.10.2"
