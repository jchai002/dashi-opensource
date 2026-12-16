# Generates QR code PNGs for each user account. Owners scan these to log in
# without credentials. Tokens are signed and expire after 30 days — re-run
# this task to regenerate when they expire.
#
# Usage:
#   bin/rails qr:generate                  # requires HOST
#   bin/rails qr:generate HOST=dev.example.com PROTOCOL=https
#
# Output: tmp/qr_codes/<business_name>_<user_id>.png (gitignored)

namespace :qr do
  desc "Generate QR code login PNGs for all user accounts"
  task generate: :environment do
    require "rqrcode"

    host = ENV.fetch("HOST")
    protocol = ENV.fetch("PROTOCOL") { "https" }

    out_dir = Rails.root.join("tmp", "qr_codes")
    FileUtils.mkdir_p(out_dir)

    User.includes(:business).find_each do |user|
      token = user.generate_token_for(:qr_login)
      url = "#{protocol}://#{host}/qr-login/#{token}"

      qr = RQRCode::QRCode.new(url)
      png = qr.as_png(size: 600, border_modules: 2)

      biz_name = user.business&.name&.parameterize || "no-business"
      filename = "#{biz_name}_user-#{user.id}.png"
      path = out_dir.join(filename)

      File.binwrite(path, png.to_s)
      puts filename
    end

    puts "\nSaved #{User.count} QR codes to #{out_dir}"
  end
end
