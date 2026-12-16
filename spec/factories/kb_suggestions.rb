FactoryBot.define do
  factory :kb_suggestion do
    business
    message
    status { :pending }
    suggested_update { "Our hours are 9am-5pm Monday through Friday" }
    original_draft { "We are open every day" }
    final_text { "We are open 9am-5pm Monday through Friday" }
  end
end
