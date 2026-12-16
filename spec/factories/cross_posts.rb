FactoryBot.define do
  factory :cross_post do
    business
    source_platform { "xiaohongshu" }
    source_url { "https://www.xiaohongshu.com/explore/abc123" }
    raw_data do
      {
        "title" => "湾区最好吃的川菜馆",
        "body" => "回锅肉超正宗，来湾区三年终于找到一家正宗川菜！",
        "hashtags" => %w[湾区美食 川菜],
        "author" => "美食探店小王",
        "note_type" => "image",
        "images" => ["https://cdn.xhscdn.com/img001.jpg", "https://cdn.xhscdn.com/img002.jpg"],
        "videos" => [],
        "thumbnails" => [],
        "source_url" => "https://www.xiaohongshu.com/explore/abc123"
      }
    end
    status { :pending }

    trait :parsed do
      status { :parsed }
      parsed_content do
        {
          "title" => "Best Sichuan Restaurant in the Bay Area",
          "body" => "Finally found authentic Sichuan food after 3 years in the Bay!",
          "hashtags" => %w[BayAreaFood Sichuan CupertinoEats],
          "author" => "美食探店小王",
          "media_urls" => ["https://cdn.xhscdn.com/img001.jpg"]
        }
      end
      media_paths { ["blob_signed_id_001", "blob_signed_id_002"] }
      ai_provider { "gemini-2.5-flash-lite" }
      ai_latency_ms { 1200 }
      ai_input_tokens { 580 }
      ai_output_tokens { 350 }
      ai_cost_cents { 0.02 }
    end

    trait :failed do
      status { :failed }
    end

    trait :douyin do
      source_platform { "douyin" }
      source_url { "https://www.douyin.com/video/123456" }
      raw_data do
        {
          "title" => "手工水饺教程",
          "body" => "奶奶的秘方",
          "hashtags" => %w[水饺 家常菜],
          "author" => "家常美食",
          "note_type" => "video",
          "images" => [],
          "videos" => ["blob:https://www.douyin.com/abc123"],
          "thumbnails" => ["https://cdn.douyin.com/thumb001.jpg"],
          "source_url" => "https://www.douyin.com/video/123456"
        }
      end
    end
  end
end
