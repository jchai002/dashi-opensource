# Demo account management for walk-in sales pitches.
#
# Two separate tasks:
#   demo:account — creates user + business on any env (local or prod)
#   demo:sheet   — generates QR code + printable HTML (local only)
#
# Usage:
#   bin/rails demo:account NAME="LuxSpa" SLUG=luxspa
#   bin/rails demo:sheet   NAME="LuxSpa" SLUG=luxspa
#
# Prod (via Docker):
#   docker exec -e NAME="LuxSpa" -e SLUG=luxspa dashi-web bin/rails demo:account

namespace :demo do
  desc "Create a demo user + business (safe to run on prod)"
  task account: :environment do
    name = ENV.fetch("NAME") { abort "Usage: bin/rails demo:account NAME=\"Business Name\" [SLUG=short]" }
    password = ENV.fetch("DEMO_PASSWORD")
    abort "DEMO_PASSWORD must contain at least 12 characters" if password.length < 12
    slug = ENV.fetch("SLUG") { name.parameterize }
    email = "#{slug}@example.test"

    user = User.find_by(email: email)
    if user
      abort "DEMO_PASSWORD does not match the account" unless user.authenticate(password)
      puts "Found existing user: #{email} (id: #{user.id})"
    else
      user = User.create!(
        provider: "email",
        uid: email,
        email: email,
        name: name,
        password: password,
        password_confirmation: password,
        confirmed_at: Time.current
      )
      puts "Created user: #{email} (id: #{user.id})"
    end

    unless user.business
      Business.create!(
        user: user,
        name: name,
        notifications_enabled: false
      )
      puts "Created business: #{name}"
    end

    puts "Account ready: #{email}"
  end

  desc "Generate QR code + printable A4 one-pager (local only)"
  task sheet: :environment do
    require "rqrcode"

    name = ENV.fetch("NAME") { abort "Usage: bin/rails demo:sheet NAME=\"Business Name\" [SLUG=short]" }
    host = ENV.fetch("HOST")
    protocol = ENV.fetch("PROTOCOL") { "https" }
    password = ENV.fetch("DEMO_PASSWORD")
    abort "DEMO_PASSWORD must contain at least 12 characters" if password.length < 12

    slug = ENV.fetch("SLUG") { name.parameterize }
    email = "#{slug}@example.test"

    user = User.find_by(email: email)
    abort "❌ No user found for #{email}. Run demo:account first." unless user
    abort "DEMO_PASSWORD does not match the account" unless user.authenticate(password)

    # -- Generate QR code ------------------------------------------------------
    token = user.generate_token_for(:qr_login)
    login_url = "#{protocol}://#{host}/qr-login/#{token}"

    qr = RQRCode::QRCode.new(login_url)
    png = qr.as_png(size: 600, border_modules: 2)

    qr_dir = Rails.root.join("tmp", "qr_codes")
    FileUtils.mkdir_p(qr_dir)
    qr_filename = "#{slug}_user-#{user.id}.png"
    qr_path = qr_dir.join(qr_filename)
    File.binwrite(qr_path, png.to_s)

    qr_b64 = Base64.strict_encode64(png.to_s)

    # -- Generate printable HTML sheet -----------------------------------------
    sheet_dir = Rails.root.join("tmp", "demo_sheets")
    FileUtils.mkdir_p(sheet_dir)
    sheet_path = sheet_dir.join("#{slug}.html")

    app_url = "#{protocol}://#{host}"

    html = <<~HTML
      <!DOCTYPE html>
      <html lang="sr">
      <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>Dashi Demo — #{name}</title>
      <style>
        @page { size: A4; margin: 12mm 14mm; }
        * { box-sizing: border-box; margin: 0; padding: 0; }
        body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; color: #1a1412; font-size: 11px; line-height: 1.45; }

        .header { display: flex; align-items: center; justify-content: space-between; border-bottom: 3px solid #E8735A; padding-bottom: 10px; margin-bottom: 12px; }
        .header-left h1 { font-size: 26px; color: #E8735A; letter-spacing: -0.5px; }
        .header-left p { font-size: 12px; color: #7a6e6b; margin-top: 2px; }
        .qr-block { text-align: center; }
        .qr-block img { width: 110px; height: 110px; }
        .qr-block .scan-label { font-size: 9px; color: #7a6e6b; margin-top: 2px; }

        .login-box { background: #faf6f4; border: 1px solid #e5e0dc; border-radius: 8px; padding: 10px 14px; margin-bottom: 14px; display: flex; align-items: center; gap: 16px; }
        .login-box .or { color: #7a6e6b; font-weight: 600; font-size: 10px; }
        .login-box .cred { font-size: 11px; }
        .login-box .cred strong { color: #E8735A; }
        .login-box .label { font-size: 9px; color: #7a6e6b; text-transform: uppercase; letter-spacing: 0.5px; }

        .steps { display: grid; grid-template-columns: 1fr 1fr; gap: 10px 16px; }
        .step { border: 1px solid #e5e0dc; border-radius: 8px; padding: 10px 12px; page-break-inside: avoid; }
        .step-num { display: inline-block; width: 22px; height: 22px; background: #E8735A; color: white; border-radius: 50%; text-align: center; line-height: 22px; font-weight: 700; font-size: 12px; margin-right: 6px; vertical-align: middle; }
        .step h2 { display: inline; font-size: 13px; vertical-align: middle; }
        .step-body { margin-top: 6px; font-size: 10.5px; color: #4a4140; }
        .step-body p { margin-bottom: 4px; }
        .step-body .path { background: #f0eae6; padding: 2px 6px; border-radius: 3px; font-family: monospace; font-size: 9.5px; white-space: nowrap; }
        .step-body ul { padding-left: 14px; margin: 3px 0; }
        .step-body li { margin-bottom: 2px; }
        .step-body .tip { color: #E8735A; font-weight: 600; }
        .step.full { grid-column: 1 / -1; }

        .footer { margin-top: 12px; text-align: center; font-size: 9px; color: #7a6e6b; border-top: 1px solid #e5e0dc; padding-top: 8px; }
        .footer a { color: #E8735A; }

        @media print {
          body { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
        }
      </style>
      </head>
      <body>

      <div class="header">
        <div class="header-left">
          <h1>Dashi</h1>
          <p>Demo nalog za <strong>#{name}</strong></p>
        </div>
        <div class="qr-block">
          <img src="data:image/png;base64,#{qr_b64}" alt="QR Login">
          <div class="scan-label">Skenirajte za prijavu</div>
        </div>
      </div>

      <div class="login-box">
        <div>
          <div class="label">Opcija 1 — QR kod</div>
          <div class="cred">Skenirajte QR kod kamerom telefona</div>
        </div>
        <div class="or">ILI</div>
        <div>
          <div class="label">Opcija 2 — Email i lozinka</div>
          <div class="cred">Otvorite <strong>#{app_url}</strong></div>
          <div class="cred">Email: <strong>#{email}</strong> &nbsp;|&nbsp; Lozinka: <strong>#{password}</strong></div>
        </div>
      </div>

      <div class="steps">

        <div class="step">
          <span class="step-num">1</span>
          <h2>Povežite platforme</h2>
          <div class="step-body">
            <p>Idite na <span class="path">Podešavanja firme → Veze sa platformama</span></p>
            <ul>
              <li><strong>Facebook:</strong> Kliknite „Poveži Facebook" → prijavite se → odobrite pristup stranicama</li>
              <li><strong>Instagram:</strong> Kliknite „Poveži Instagram" → prijavite se sa profesionalnim nalogom (Biznis ili Kreator)</li>
              <li><strong>Google:</strong> Kliknite „Poveži Google" → prijavite se sa Google nalogom koji je povezan sa vašim Google Business profilom → izaberite lokaciju vaše firme</li>
            </ul>
            <p class="tip">Posle povezivanja, Dashi automatski prima poruke i recenzije.</p>
          </div>
        </div>

        <div class="step">
          <span class="step-num">2</span>
          <h2>Podesite obaveštenja</h2>
          <div class="step-body">
            <p>Kada klijent pošalje poruku, Dashi napravi nacrt odgovora i pošalje vam ga na odobrenje.</p>
            <p>Izaberite kanal na <span class="path">Podešavanja firme → Obaveštenja</span>:</p>
            <ul>
              <li><strong>WhatsApp:</strong> Unesite broj sa pozivnim brojem (npr. +381 64 ...)</li>
              <li><strong>Telegram:</strong> Kliknite „Povežite vaš Telegram" → otvorite Telegram → pokrenite bota</li>
              <li><strong>SMS:</strong> Unesite broj telefona</li>
            </ul>
            <p class="tip">Preporučujemo WhatsApp ili Telegram — besplatno je!</p>
          </div>
        </div>

        <div class="step">
          <span class="step-num">3</span>
          <h2>AI automatski odgovor</h2>
          <div class="step-body">
            <p>Idite na <span class="path">Podešavanja firme → AI automatski odgovor</span></p>
            <p>Za svaku platformu (Facebook, Instagram, Google) birate:</p>
            <ul>
              <li><strong>Isključeno:</strong> Uvek šalje nacrt vama na odobrenje</li>
              <li><strong>Kada je siguran:</strong> Automatski odgovara samo kada je AI siguran u odgovor</li>
              <li><strong>Uvek:</strong> Automatski odgovara na sve poruke (možete pregledati na kontrolnoj tabli)</li>
            </ul>
            <p class="tip">Počnite sa „Isključeno" dok ne izgradite bazu znanja.</p>
          </div>
        </div>

        <div class="step">
          <span class="step-num">4</span>
          <h2>Poslovni asistent i baza znanja</h2>
          <div class="step-body">
            <p>Kliknite <span class="path">Kontrolna tabla → Izmeni sa AI</span> da pokrenete poslovnog asistenta.</p>
            <p>Dodajte informacije o firmi kroz razgovor:</p>
            <ul>
              <li>Otkucajte informacije (radno vreme, usluge, cene, pravila...)</li>
              <li>Otpremite dokumente (PDF, Word, Excel, slike)</li>
              <li>Nalepite URL vašeg sajta — Dashi će ga pročitati</li>
            </ul>
            <p>Kada završite, kliknite „Gotovo".</p>
            <p class="tip">Što više informacija dodate, to su odgovori bolji i precizniji!</p>
          </div>
        </div>

        <div class="step full">
          <span class="step-num">5</span>
          <h2>Obezbedite vaš nalog</h2>
          <div class="step-body" style="display: flex; gap: 20px;">
            <div style="flex: 1;">
              <p>Idite na <span class="path">Podešavanja naloga</span> (ikonica u gornjem desnom uglu):</p>
              <ul>
                <li><strong>Promenite email:</strong> Zamenite demo email (<strong>#{email}</strong>) vašim pravim email-om</li>
                <li><strong>Promenite lozinku:</strong> Postavite novu, sigurnu lozinku umesto demo lozinke</li>
              </ul>
              <p class="tip">Ovo je važno — demo lozinka nije sigurna za stalni rad!</p>
            </div>
            <div style="flex: 1;">
              <p><strong>Kako Dashi radi u praksi:</strong></p>
              <p>Klijent pošalje poruku na Facebook/Instagram/Google → Dashi napravi nacrt odgovora koristeći bazu znanja → šalje vam nacrt na WhatsApp/Telegram → vi odobrite jednim klikom ili izmenite → Dashi pošalje odgovor klijentu.</p>
              <p class="tip" style="margin-top: 4px;">Sve se dešava automatski — vi samo odobravate!</p>
            </div>
          </div>
        </div>

      </div>

      <div class="footer">
        Ovaj demo nalog ističe za 30 dana. &nbsp;|&nbsp; Pitanja? Kontaktirajte nas na <a href="https://heydashi.com">heydashi.com</a> &nbsp;|&nbsp; QR kod važi do #{(Date.today + 30).strftime("%d.%m.%Y.")}
      </div>

      </body>
      </html>
    HTML

    File.write(sheet_path, html)

    puts "✅ Sheet ready!"
    puts "   QR code: #{qr_path}"
    puts "   Sheet:   #{sheet_path}"
    puts "\n   Open: file://#{sheet_path}"
  end
end
