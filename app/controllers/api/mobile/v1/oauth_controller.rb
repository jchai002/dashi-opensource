# Bridges browser-based OmniAuth sign-in into native mobile bearer-token auth.
class Api::Mobile::V1::OauthController < ApplicationController
  SUPPORTED_PROVIDERS = %w[google].freeze
  ALLOWED_REDIRECT_SCHEMES = %w[dashi exp].freeze

  skip_before_action :verify_authenticity_token, only: :exchange
  rescue_from ActionController::ParameterMissing, with: :render_parameter_missing

  def start
    provider = params[:provider].to_s
    unless SUPPORTED_PROVIDERS.include?(provider)
      render_oauth_error("unsupported_oauth_provider", status: :not_found)
      return
    end

    redirect_uri = params.require(:redirect_uri)
    unless allowed_redirect_uri?(redirect_uri)
      render_oauth_error("invalid_redirect_uri", status: :unprocessable_content)
      return
    end

    if ActiveModel::Type::Boolean.new.cast(params[:check])
      render json: { ok: true, provider: provider }
      return
    end

    session[:mobile_oauth] = {
      provider: provider,
      redirect_uri: redirect_uri,
      device_name: params[:device_name].presence,
      user_agent: request.user_agent,
      created_at: Time.current.to_i
    }

    render html: oauth_post_form(provider).html_safe
  end

  def exchange
    exchange = MobileOauthExchange.find_redeemable(params.require(:code))
    unless exchange
      render_oauth_error("oauth_code_invalid", status: :unauthorized)
      return
    end

    mobile_session, raw_token = exchange.redeem!(
      device_name: params[:device_name],
      user_agent: request.user_agent
    )

    unless mobile_session
      render_oauth_error("oauth_code_invalid", status: :unauthorized)
      return
    end

    render json: {
      authenticated: true,
      token_type: "Bearer",
      token: raw_token,
      mobile_session: {
        id: mobile_session.id,
        device_name: mobile_session.device_name,
        last_used_at: mobile_session.last_used_at&.iso8601,
        created_at: mobile_session.created_at&.iso8601
      },
      profile: Mobile::ProfileSerializer.render(mobile_session.user, url_options: serializer_url_options)
    }
  end

  private

  def switch_locale(&action)
    candidate = params[:locale].presence || request.headers["X-Locale"].presence || cookies[:locale].presence
    locale = normalized_mobile_locale(candidate || I18n.default_locale)
    locale = I18n.default_locale unless I18n.available_locales.map(&:to_s).include?(locale)

    I18n.with_locale(locale, &action)
  end

  def render_oauth_error(code, status:, **message_values)
    render json: {
      error: {
        code: code,
        message: mobile_error_message(code, **message_values)
      }
    }, status: status
  end

  def render_parameter_missing(error)
    render_oauth_error("parameter_missing", status: :bad_request, param: error.param)
  end

  def mobile_error_message(code, **values)
    I18n.t(
      "api.mobile.errors.#{code}",
      **values,
      default: I18n.t("api.mobile.errors.#{code}", **values, locale: :en, default: code.to_s.humanize)
    )
  end

  def normalized_mobile_locale(candidate)
    normalized = candidate.to_s
    return "zh-CN" if normalized == "zh"

    normalized
  end

  def oauth_post_form(provider)
    action = ERB::Util.html_escape("/auth/#{provider}")
    token = ERB::Util.html_escape(form_authenticity_token)
    nonce = ERB::Util.html_escape(content_security_policy_nonce)

    <<~HTML
      <!doctype html>
      <html>
        <head>
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <title>Dashi</title>
          <style>
            body {
              background: #fbfaf7;
              margin: 0;
            }
          </style>
        </head>
        <body>
          <form id="oauth-form" action="#{action}" method="post">
            <input type="hidden" name="authenticity_token" value="#{token}">
            <input type="hidden" name="prompt" value="select_account">
          </form>
          <script nonce="#{nonce}">
            (function() {
              var submitted = false;

              function submitOauthForm() {
                if (submitted) return;

                var form = document.getElementById("oauth-form");
                if (!form) return;

                submitted = true;
                form.submit();
              }

              submitOauthForm();
              window.addEventListener("load", submitOauthForm);
              window.setTimeout(submitOauthForm, 50);
            })();
          </script>
          <noscript>
            <button form="oauth-form" type="submit">Continue</button>
          </noscript>
        </body>
      </html>
    HTML
  end

  def allowed_redirect_uri?(redirect_uri)
    uri = URI.parse(redirect_uri)
    return true if ALLOWED_REDIRECT_SCHEMES.include?(uri.scheme)

    Rails.env.local? && uri.scheme.in?(%w[http https]) && uri.host.in?(%w[localhost 127.0.0.1])
  rescue URI::InvalidURIError
    false
  end

  def serializer_url_options
    options = { host: request.host, protocol: request.protocol }
    options[:port] = request.port unless standard_request_port?
    options
  end

  def standard_request_port?
    (request.ssl? && request.port == 443) || (!request.ssl? && request.port == 80)
  end
end
