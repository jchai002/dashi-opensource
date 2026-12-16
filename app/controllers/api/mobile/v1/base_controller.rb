# Base controller for the isolated mobile JSON API stack.
class Api::Mobile::V1::BaseController < ActionController::API
  attr_reader :current_user, :current_business, :current_mobile_session

  around_action :switch_locale
  before_action :authenticate_mobile_session!

  rescue_from ActiveRecord::RecordNotFound, with: :render_not_found
  rescue_from ActionController::ParameterMissing, with: :render_parameter_missing
  rescue_from Billing::LimitExceeded, with: :render_billing_limit_exceeded

  private

  def authenticate_mobile_session!
    session = MobileSession.find_by_raw_token(bearer_token)

    unless session
      render_error("unauthorized", status: :unauthorized)
      return
    end

    @current_mobile_session = session
    @current_user = session.user
    @current_business = current_user.business
    current_mobile_session.touch_used!
  end

  def bearer_token
    match = request.authorization.to_s.match(/\ABearer\s+(.+)\z/i)
    match&.[](1)&.strip
  end

  def switch_locale(&action)
    I18n.with_locale(requested_locale, &action)
  end

  def requested_locale
    candidate = params[:locale].presence || request.headers["X-Locale"].presence
    return I18n.default_locale if candidate.blank?

    normalized = normalized_mobile_locale(candidate)
    I18n.available_locales.map(&:to_s).include?(normalized) ? normalized.to_sym : I18n.default_locale
  end

  def render_not_found
    render_error("not_found", status: :not_found)
  end

  def render_parameter_missing(error)
    render_error("parameter_missing", status: :bad_request, param: error.param)
  end

  def render_billing_limit_exceeded(error)
    render json: {
      error: {
        code: "billing_limit_exceeded",
        category: error.category,
        message: error.message
      }
    }, status: :payment_required
  end

  def render_validation_errors(record, code: "validation_failed")
    render json: {
      error: {
        code: code,
        message: record.errors.full_messages.to_sentence,
        details: record.errors.to_hash(true)
      }
    }, status: :unprocessable_entity
  end

  def render_error(code, message = nil, status:, **message_values)
    message ||= mobile_error_message(code, **message_values)
    render json: { error: { code: code, message: message } }, status: status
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

  def serializer_url_options
    options = { host: request.host, protocol: request.protocol }
    options[:port] = request.port unless standard_request_port?
    options
  end

  def standard_request_port?
    (request.ssl? && request.port == 443) || (!request.ssl? && request.port == 80)
  end
end
