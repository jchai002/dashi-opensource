# Provides shared nav item definitions for desktop and mobile navbars.
# Avoids duplicating the same link list in two places in _navbar.html.erb.
module NavbarHelper
  # Returns an array of { label:, path: } hashes for the current user's nav links.
  def nav_items
    if admin?
      [{ label: t("navbar.admin"), path: admin_root_path }]
    elsif current_business
      items = [
        { label: t("navbar.dashboard"), path: business_path(current_business) },
        { label: t("navbar.conversations"), path: conversations_path }
      ]
      if current_business.bookable_resources.active.exists?
        items << { label: t("navbar.bookings"), path: bookings_path }
      end
      items << {
        label: t("navbar.posts_menu"), dropdown: [
          { label: t("navbar.cross_posts"), path: cross_posts_path },
          { label: t("navbar.posts"), path: generated_posts_path },
          { label: t("navbar.media"), path: media_items_path }
        ]
      }
      items
    else
      []
    end
  end
end
