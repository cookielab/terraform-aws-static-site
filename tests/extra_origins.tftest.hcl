# A SPA with an API and a second S3 bucket behind the same distribution:
# no error-page rewrite (API 404s stay 404), extra origins and ordered behaviours.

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

# Known values at plan time for the computed attributes the assertions read.
override_resource {
  target          = aws_cloudfront_origin_access_control.this
  override_during = plan
  values          = { id = "oac-module" }
}

override_module {
  target = module.s3_bucket
  outputs = {
    s3_bucket_id                          = "site-example"
    s3_bucket_arn                         = "arn:aws:s3:::site-example"
    s3_bucket_bucket_regional_domain_name = "site-example.s3.eu-west-1.amazonaws.com"
  }
}

override_module {
  target  = module.certificate
  outputs = { acm_certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/x" }
}

variables {
  domains            = ["site.example.com"]
  domain_zone_id     = "Z1"
  s3_bucket_name     = "site-example"
  enable_deploy_user = false

  custom_error_responses_enabled = false
  http_version                   = "http2and3"
  default_compress               = true
  default_allowed_methods        = ["GET", "HEAD"]
  default_cache_policy_id        = "cp-optimized"

  extra_origins = {
    media = {
      domain_name = "media.s3.eu-west-1.amazonaws.com"
      type        = "s3"
      origin_path = "/public"
    }
    api = {
      domain_name = "api.example.com"
      type        = "https"
      origin_path = "/help"
    }
  }

  ordered_cache_behaviors = [
    {
      path_pattern             = "/api/*"
      origin                   = "api"
      allowed_methods          = ["DELETE", "GET", "HEAD", "OPTIONS", "PATCH", "POST", "PUT"]
      cache_policy_id          = "cp-disabled"
      origin_request_policy_id = "orp-all"
    },
    {
      path_pattern               = "/media/*"
      origin                     = "media"
      allowed_methods            = ["GET", "HEAD"]
      cache_policy_id            = "cp-optimized"
      response_headers_policy_id = "rhp-security"
    },
  ]
}

run "extra_origins" {
  command = plan

  assert {
    condition     = length(aws_cloudfront_distribution.this.custom_error_response) == 0
    error_message = "Custom error responses must be off."
  }

  assert {
    condition     = aws_cloudfront_distribution.this.http_version == "http2and3"
    error_message = "HTTP version must follow the input."
  }

  assert {
    condition     = length(aws_cloudfront_distribution.this.origin) == 3
    error_message = "Site bucket plus two extra origins expected."
  }

  assert {
    condition = anytrue([
      for o in aws_cloudfront_distribution.this.origin :
      o.origin_id == "media" && o.origin_path == "/public" && o.origin_access_control_id == "oac-module" && length(o.custom_origin_config) == 0
    ])
    error_message = "The s3 extra origin must use the module OAC and keep its origin path."
  }

  assert {
    condition = anytrue([
      for o in aws_cloudfront_distribution.this.origin :
      o.origin_id == "api" && o.origin_path == "/help" && try(one(o.custom_origin_config).origin_protocol_policy, "") == "https-only"
    ])
    error_message = "The https extra origin must be https-only and keep its origin path."
  }

  assert {
    condition     = length(aws_cloudfront_distribution.this.ordered_cache_behavior) == 2
    error_message = "Two ordered behaviours expected."
  }

  assert {
    condition     = aws_cloudfront_distribution.this.ordered_cache_behavior[0].path_pattern == "/api/*" && aws_cloudfront_distribution.this.ordered_cache_behavior[0].target_origin_id == "api"
    error_message = "Behaviours must keep list order and route to their origin."
  }

  assert {
    condition     = aws_cloudfront_distribution.this.ordered_cache_behavior[1].response_headers_policy_id == "rhp-security" && aws_cloudfront_distribution.this.ordered_cache_behavior[1].compress
    error_message = "Behaviour policies must pass through and compression must be on."
  }

  assert {
    condition     = aws_cloudfront_distribution.this.default_cache_behavior[0].cache_policy_id == "cp-optimized" && length(aws_cloudfront_distribution.this.default_cache_behavior[0].forwarded_values) == 0
    error_message = "A default cache policy replaces forwarded_values."
  }

  assert {
    condition     = length(aws_cloudfront_distribution.this.default_cache_behavior[0].allowed_methods) == 2 && aws_cloudfront_distribution.this.default_cache_behavior[0].compress
    error_message = "Default behaviour methods and compression must follow the inputs."
  }
}

run "origin_must_exist" {
  command = plan

  variables {
    ordered_cache_behaviors = [
      {
        path_pattern    = "/x/*"
        origin          = "missing"
        allowed_methods = ["GET", "HEAD"]
        cache_policy_id = "cp"
      },
    ]
  }

  expect_failures = [aws_cloudfront_distribution.this]
}
