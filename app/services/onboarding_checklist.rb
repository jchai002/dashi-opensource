# Business-type onboarding checklists. Defines what info the AI should gather
# for each type of business during the assistant interview. The AI checks
# what's already in the KB and only asks for what's missing.
# Fallback is :default for unknown types.
class OnboardingChecklist
  CHECKLISTS = {
    restaurant: [
      "Business name and type",
      "Hours of operation (weekdays, weekends, holidays)",
      "Location / address",
      "Number of tables and seating types (e.g., 10 four-seat tables, 3 two-seat tables, 1 large round table for 8)",
      "Average meal duration",
      "Menu highlights or full menu with pricing",
      "Reservation policy (walk-in, reservation required, etc.)",
      "Delivery/takeout options",
      "Contact info (phone, website)",
      "What makes them special / unique selling points",
      "Languages spoken"
    ],
    salon: [
      "Business name and type",
      "Hours of operation",
      "Location / address",
      "Staff names and specialties (e.g., Tammy - manicure, pedicure; Lisa - gel, acrylic)",
      "Services offered with duration and pricing (e.g., Manicure 30 min $25, Pedicure 45 min $35)",
      "Walk-in vs appointment-only policy",
      "Contact info (phone, website)",
      "What makes them special / unique selling points",
      "Languages spoken"
    ],
    fitness: [
      "Business name and type",
      "Hours of operation",
      "Location / address",
      "Instructor/trainer names and specialties",
      "Classes or sessions offered with duration and pricing",
      "Number of rooms, courts, lanes, or equipment available for booking",
      "Booking policy (drop-in, reservation, membership required)",
      "Contact info (phone, website)",
      "What makes them special / unique selling points",
      "Languages spoken"
    ],
    retail: [
      "Business name and type",
      "Hours of operation",
      "Location / address",
      "Main product categories and brands carried",
      "Price ranges or key product pricing",
      "Delivery / shipping options and fees",
      "Return / exchange policy",
      "Contact info (phone, website)",
      "What makes them special / unique selling points",
      "Languages spoken"
    ],
    medical: [
      "Business name and type (clinic, dentist, optometrist, etc.)",
      "Hours of operation",
      "Location / address",
      "Practitioners — names, specialties, languages spoken",
      "Services offered with typical duration",
      "Insurance accepted / payment options",
      "Appointment policy (walk-in, appointment-only, telehealth)",
      "Contact info (phone, website)",
      "What makes them special / unique selling points",
      "Languages spoken"
    ],
    auto: [
      "Business name and type (repair shop, detailing, dealership, etc.)",
      "Hours of operation",
      "Location / address",
      "Services offered with typical duration and pricing",
      "Brands / vehicle types serviced",
      "Appointment vs walk-in policy",
      "Warranty or guarantee policy",
      "Contact info (phone, website)",
      "What makes them special / unique selling points",
      "Languages spoken"
    ],
    creative: [
      "Business name and type (photography, web design, artist, videographer, etc.)",
      "Hours of operation / availability",
      "Location / service area",
      "Team members — names, roles, specialties, portfolio links",
      "Services offered with pricing or packages (e.g., wedding photography $2000, headshots $200/session)",
      "Typical turnaround time",
      "Booking / consultation process (free consult, deposit required, etc.)",
      "Contact info (phone, website, social media)",
      "What makes them special / style / unique selling points",
      "Languages spoken"
    ],
    education: [
      "Business name and type (tutoring, music school, language school, etc.)",
      "Hours of operation",
      "Location / address",
      "Instructors — names, subjects, qualifications",
      "Classes or programs offered with duration and pricing",
      "Age groups or levels served",
      "Trial lesson / enrollment policy",
      "Contact info (phone, website)",
      "What makes them special / unique selling points",
      "Languages spoken"
    ],
    lodging: [
      "Business name and type (hotel, B&B, vacation rental, etc.)",
      "Check-in / check-out times",
      "Location / address",
      "Room types, capacity, and nightly rates",
      "Amenities (WiFi, parking, breakfast, pool, etc.)",
      "Cancellation / refund policy",
      "Contact info (phone, website)",
      "What makes them special / unique selling points",
      "Languages spoken"
    ],
    default: [
      "Business name and type",
      "Hours of operation",
      "Location / address",
      "Services or products offered",
      "Pricing",
      "Staff or resources available for booking (if applicable — names, count, session durations)",
      "Contact info (phone, website)",
      "What makes them special / unique selling points",
      "Common customer questions and answers",
      "Languages spoken"
    ]
  }.freeze

  # Maps owner's description of their business to a checklist key.
  TYPE_ALIASES = {
    restaurant: %w[restaurant cafe diner bistro bar grill pizzeria bakery food truck catering sushi ramen noodle dim_sum],
    salon: %w[salon spa nail hair barber beauty massage wax tattoo],
    fitness: %w[gym fitness yoga pilates crossfit boxing martial_arts swimming scuba diving dance studio],
    retail: %w[retail store shop boutique market grocery liquor jewelry clothing apparel electronics furniture mattress],
    medical: %w[medical clinic dentist dental doctor physician optometrist chiropractor therapy therapist veterinary vet],
    auto: %w[auto mechanic repair detailing car wash dealership tire body_shop],
    creative: %w[photography photographer videographer video film design designer web_design graphic artist illustration tattoo art studio creative freelance],
    education: %w[tutor tutoring school music lesson language learning academy],
    lodging: %w[hotel motel hostel inn lodge resort airbnb vacation_rental bed_and_breakfast bnb]
  }.freeze

  def self.for(business_type)
    return CHECKLISTS[:default] if business_type.blank?

    normalized = business_type.to_s.downcase.gsub(/[^a-z0-9_]/, "_")
    key = TYPE_ALIASES.find { |_k, aliases| aliases.any? { |a| normalized.include?(a) } }&.first
    CHECKLISTS[key || :default]
  end

  def self.detect_type(text)
    text = text.to_s.downcase
    TYPE_ALIASES.each do |key, aliases|
      return key.to_s if aliases.any? { |a| text.include?(a) }
    end
    nil
  end
end
