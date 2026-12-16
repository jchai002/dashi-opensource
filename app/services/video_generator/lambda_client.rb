# S3 helper for Remotion Lambda rendering. Uploads photo assets to the
# Remotion S3 bucket so Lambda can fetch them during rendering.
# The actual Lambda invocation is handled by render_lambda.mjs (Node.js SDK).
#
# Requires AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, AWS_REGION env vars.
module VideoGenerator
  class LambdaClient
    REGION = ENV.fetch("AWS_REGION", "us-east-1")

    def initialize
      @s3 = Aws::S3::Client.new(region: REGION)
    end

    # Uploads a file to the Remotion S3 bucket and returns its public URL.
    def upload_to_s3(key:, body:, content_type:)
      bucket = remotion_bucket
      @s3.put_object(
        bucket: bucket,
        key: "inputs/#{key}",
        body: body,
        content_type: content_type
      )
      "https://#{bucket}.s3.#{REGION}.amazonaws.com/inputs/#{key}"
    end

    private

    def remotion_bucket
      @remotion_bucket ||= find_remotion_bucket
    end

    def find_remotion_bucket
      resp = @s3.list_buckets
      bucket = resp.buckets.find { |b| b.name.start_with?("remotionlambda-") }
      raise "No Remotion bucket found. Run: npx remotion lambda sites create" unless bucket
      bucket.name
    end
  end
end
