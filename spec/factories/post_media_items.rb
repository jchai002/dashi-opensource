FactoryBot.define do
  factory :post_media_item do
    generated_post
    media_item
    position { 0 }
  end
end
