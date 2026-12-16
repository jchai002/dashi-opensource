# Owner-facing billing entry point. Starts Stripe Checkout for upgrades, opens
# Stripe's customer portal for subscription changes, and shows usage limits.
class BillingController < ApplicationController
  before_action :require_auth

  def show
    @business = current_business
    return if @business

    redirect_to root_path, alert: t("billing.errors.business_required")
  end

  def checkout
    business = current_business
    unless business
      redirect_to root_path, alert: t("billing.errors.business_required")
      return
    end

    if business.pro? && business.subscription_status.in?(%w[active trialing])
      redirect_to billing_path, notice: t("billing.already_pro", default: I18n.t("billing.already_pro", locale: :en))
      return
    end

    session = Billing::StripeCheckout.create_session(
      business: business,
      success_url: success_billing_url,
      cancel_url: billing_url
    )
    redirect_to session.url, allow_other_host: true
  rescue Billing::StripeCheckout::NotConfigured
    redirect_to billing_path, alert: t("billing.errors.stripe_not_configured")
  rescue Stripe::StripeError => e
    Rails.logger.warn("[Billing] Stripe checkout failed for business #{business&.id}: #{e.message}")
    redirect_to billing_path, alert: t("billing.errors.checkout_failed")
  end

  def smoke_test_checkout
    business = current_business
    unless business
      redirect_to root_path, alert: t("billing.errors.business_required")
      return
    end

    unless admin_impersonating?
      redirect_to billing_path, alert: t("flash.not_authorized")
      return
    end

    if business.pro? && business.subscription_status.in?(%w[active trialing])
      redirect_to billing_path, notice: t("billing.already_pro", default: I18n.t("billing.already_pro", locale: :en))
      return
    end

    admin_user_id = session[:admin_user_id].to_s
    checkout_session = Billing::StripeCheckout.create_session(
      business: business,
      success_url: success_billing_url,
      cancel_url: billing_url,
      price_id: ENV["STRIPE_SMOKE_TEST_PRICE_ID"],
      metadata: {
        smoke_test: "true",
        admin_user_id: admin_user_id
      }
    )
    redirect_to checkout_session.url, allow_other_host: true
  rescue Billing::StripeCheckout::NotConfigured
    redirect_to billing_path,
      alert: t(
        "billing.errors.smoke_test_not_configured",
        default: I18n.t("billing.errors.smoke_test_not_configured", locale: :en)
      )
  rescue Stripe::StripeError => e
    Rails.logger.warn("[Billing] Stripe smoke test checkout failed for business #{business&.id}: #{e.message}")
    redirect_to billing_path, alert: t("billing.errors.checkout_failed")
  end

  def portal
    business = current_business
    unless business
      redirect_to root_path, alert: t("billing.errors.business_required")
      return
    end

    session = Billing::StripePortal.create_session(
      business: business,
      return_url: billing_url
    )
    redirect_to session.url, allow_other_host: true
  rescue Billing::StripePortal::NotConfigured
    redirect_to billing_path, alert: t("billing.errors.stripe_not_configured")
  rescue Billing::StripePortal::MissingCustomer
    redirect_to billing_path, alert: t("billing.errors.portal_not_available")
  rescue Stripe::StripeError => e
    Rails.logger.warn("[Billing] Stripe portal failed for business #{business&.id}: #{e.message}")
    redirect_to billing_path, alert: t("billing.errors.portal_failed")
  end

  def success
    redirect_to billing_path, notice: t("billing.checkout_success")
  end
end
