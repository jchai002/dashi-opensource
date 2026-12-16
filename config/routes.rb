Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  # Auth
  get  "auth/:provider/callback", to: "sessions#create"
  get  "auth/failure",            to: "sessions#failure"
  get  "login",                   to: "sessions#new"
  post "login",                   to: "sessions#create_with_password"
  delete "logout",                to: "sessions#destroy"
  get  "signup",                  to: "registrations#new"
  post "signup",                  to: "registrations#create"
  get  "confirm",                 to: "confirmations#show"
  get  "forgot-password",          to: "password_resets#new", as: :forgot_password
  post "forgot-password",          to: "password_resets#create"
  get  "reset-password",           to: "password_resets#edit", as: :reset_password
  patch "reset-password",          to: "password_resets#update"

  # Onboarding — notification channel setup only
  resource :onboarding, only: [:show], controller: "onboarding" do
    patch :setup_notifications, on: :member
    get :telegram_status, on: :member
  end

  # Business Assistant — AI chat for KB/TN management
  resource :business_assistant, only: [:show, :create], controller: "business_assistant" do
    patch :complete, on: :member
  end
  namespace :business_assistant do
    resources :voice_sessions, only: [:create]
    resources :voice_transcripts, only: [:create]
  end

  # Webhooks
  namespace :webhooks do
    get  "meta", to: "meta#verify"
    post "meta", to: "meta#create"
    get  "instagram", to: "instagram#verify"
    post "instagram", to: "instagram#create"
    post "twilio",    to: "twilio#create"
    post "telegram",  to: "telegram#create"
    get  "whatsapp",  to: "whatsapp#verify"
    post "whatsapp",  to: "whatsapp#create"
    post "stripe",    to: "stripe#create"
    post "meta/deauth", to: "meta_deauth#create"
  end

  # OAuth (platform connections — separate from sign-in)
  namespace :oauth do
    get    "google",                    to: "google#redirect"
    get    "google/callback",            to: "google#callback"
    post   "google/select_location",     to: "google#select_location"
    delete "google",                     to: "google#destroy"
    get    "meta",                    to: "meta#redirect"
    get    "meta/callback",           to: "meta#callback"
    delete "meta",                    to: "meta#destroy"
    get    "instagram",              to: "instagram#redirect"
    get    "instagram/callback",     to: "instagram#callback"
    delete "instagram",              to: "instagram#destroy"
  end

  # Chrome extension APIs. The /api/cb routes are legacy aliases kept for
  # already-published extension versions; new extension builds use explicit
  # /api/cross_posts and /api/generated_posts endpoints.
  namespace :api do
    namespace :mobile do
      namespace :v1 do
        resource :profile, only: [:show], controller: "profile"
        post "signup", to: "registrations#create"
        post "login", to: "sessions#create"
        post "login/apple", to: "apple_sessions#create"
        delete "logout", to: "sessions#destroy"
        get "me", to: "sessions#show"
        resource :account, only: [:destroy], controller: "account" do
          patch :change_email
          patch :change_password
        end
        resources :assistant_messages, only: [:index, :create]
        resources :media_items, only: [:index, :create, :destroy]
        resources :generated_posts, only: [:index, :create, :show, :destroy] do
          post :quick_create, on: :collection
          patch :update_caption, on: :member
          post :regenerate, on: :member
          get "assets/:blob_id", to: "assets#show", as: :asset
        end
        patch "profile/complete_onboarding", to: "profile#complete_onboarding"
        get "oauth/:provider/start", to: "oauth#start", as: :oauth_start
        post "oauth/exchange", to: "oauth#exchange", as: :oauth_exchange
        get "status", to: "status#show"
      end
    end

    scope :cross_posts, as: :cross_posts do
      post   "parse",        to: "content_bridge#parse", as: :parse
      post   "adapt",        to: "content_bridge#adapt", as: :adapt
      get    "content/:id",  to: "content_bridge#show", as: :content
      post   "posted",       to: "content_bridge#posted", as: :posted
    end

    resources :generated_posts, only: [] do
      post :posted, on: :member
    end

    scope :cb do
      post   "parse",        to: "content_bridge#parse"
      post   "adapt",        to: "content_bridge#adapt"
      get    "content/:id",  to: "content_bridge#show", as: :cross_post
      post   "posted",       to: "content_bridge#posted"
    end
  end

  # Manual platform connections (paste URL/ID instead of OAuth)
  resources :platform_connections, only: [:create, :update, :destroy]

  # Dashboard
  resources :businesses, only: [:index, :show, :edit, :update] do
    patch :set_default_posting_target, on: :member
    patch :set_monitored, on: :member
    get :telegram_status, on: :member
    delete :unlink_telegram, on: :member
    post :bulk_reply_reviews, on: :member
  end
  resource :account, only: [:edit], controller: "account" do
    patch :change_password
    patch :change_email
    delete :destroy
  end
  resource :billing, only: [:show], controller: "billing" do
    post :checkout
    post :smoke_test_checkout
    post :portal
    get :success
  end
  resources :conversations, only: [:index, :show]
  resources :media_items, only: [:index, :create, :destroy], path: "media" do
    delete :bulk_destroy, on: :collection
  end
  resources :generated_posts, only: [:index, :new, :create, :show, :destroy], path: "posts" do
    post :quick_create, on: :collection
    get :show_content, on: :member
    patch :update_caption, on: :member
    post :regenerate, on: :member
    post :generate_for_platform, on: :member
    post :publish, on: :member
    post :mark_posted, on: :member
  end
  resources :cross_posts, only: [:index, :show, :destroy], path: "cross-posts" do
    post :adapt, on: :member
    patch :update_adaptation, on: :member
    post :publish, on: :member
    post :mark_posted, on: :member
  end
  resources :bookings, only: [:index]
  resources :kb_suggestions, only: [] do
    post :accept, on: :member
    post :reject, on: :member
  end
  resources :messages, only: [] do
    post :approve, on: :member
    post :reject, on: :member
    post :draft, on: :member
    post :redraft, on: :member
    post :update_draft, on: :member
    post :retry_send, on: :member
    post :update_reply, on: :member
    post :delete_reply, on: :member
    post :report_draft, on: :member
  end

  # Admin
  namespace :admin do
    get "/", to: "dashboard#index", as: :root
    resources :businesses, only: [:show, :update]
    resources :music_tracks, only: [:index, :create, :destroy] do
      patch :toggle_active, on: :member
      post :reclassify, on: :member
    end
    post "impersonate/:user_id", to: "impersonations#create", as: :impersonate
    delete "impersonate", to: "impersonations#destroy", as: :stop_impersonating
  end

  # Public demo pages for Meta app review (no auth required)
  get "demo",       to: "demo#show"
  get "demo/edit",  to: "demo#edit"
  get "oauth-demo", to: "demo#oauth"
  delete "demo/reset", to: "demo#reset", as: :demo_reset
  post "demo/sync_reviews", to: "demo#sync_reviews", as: :demo_sync_reviews

  # QR code login — scanned by business owners to sign in without credentials
  get "qr-login/:token", to: "sessions#qr_login", as: :qr_login

  root to: "sessions#new"
end
