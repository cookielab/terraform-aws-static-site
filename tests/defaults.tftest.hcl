# Without the new inputs the distribution must stay exactly as before 4.17.0,
# so existing users of the module see no diff.

mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{}" }
  }
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
  mock_data "aws_region" {
    defaults = { name = "eu-west-1", region = "eu-west-1" }
  }
}

mock_provider "aws" {
  alias = "us_east_1"
}


variables {
  domains            = ["site.example.com"]
  domain_zone_id     = "Z1"
  s3_bucket_name     = "site-example"
  enable_deploy_user = false
}

run "defaults" {
  command = plan

  assert {
    condition     = length(aws_cloudfront_distribution.this.custom_error_response) == 2
    error_message = "Custom error responses must stay on by default."
  }

  assert {
    condition     = coalesce(aws_cloudfront_distribution.this.http_version, "http2") == "http2"
    error_message = "HTTP version must stay http2 by default."
  }

  assert {
    condition     = length(aws_cloudfront_distribution.this.origin) == 1
    error_message = "Only the site bucket origin by default."
  }

  assert {
    condition     = length(aws_cloudfront_distribution.this.ordered_cache_behavior) == 0
    error_message = "No ordered behaviours by default."
  }

  assert {
    condition     = aws_cloudfront_distribution.this.default_cache_behavior[0].cache_policy_id == null
    error_message = "Default behaviour must keep forwarded_values by default."
  }

  assert {
    condition     = length(aws_cloudfront_distribution.this.default_cache_behavior[0].forwarded_values) == 1
    error_message = "Default behaviour must keep forwarded_values by default."
  }

  assert {
    condition     = length(aws_cloudfront_distribution.this.default_cache_behavior[0].allowed_methods) == 7
    error_message = "Default behaviour must allow all 7 methods by default."
  }

  assert {
    condition     = coalesce(aws_cloudfront_distribution.this.default_cache_behavior[0].compress, false) == false
    error_message = "Default behaviour must stay uncompressed by default."
  }
}
