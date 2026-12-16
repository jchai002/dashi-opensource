# Lets an admin log in as any user with one click, and switch back.
# Stores the real admin's user ID in session[:admin_user_id] so we can
# restore it later. The impersonation banner in the navbar shows a
# "Stop impersonating" link to return to the admin account.
module Admin
  class ImpersonationsController < ApplicationController
    before_action :require_admin, only: :create

    def create
      user = User.find(params[:user_id])
      admin_id = current_user.id
      reset_session
      session[:admin_user_id] = admin_id
      session[:user_id] = user.id
      redirect_to root_path, notice: "Now viewing as #{user.email}"
    end

    def destroy
      admin_id = session.delete(:admin_user_id)
      if admin_id
        session[:user_id] = admin_id
        redirect_to admin_root_path, notice: "Switched back to admin."
      else
        redirect_to root_path
      end
    end
  end
end
