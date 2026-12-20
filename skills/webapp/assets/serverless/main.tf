# CloudFront sends static files to S3 and everything else to one REST API
# Gateway. API Gateway sends /v1 to the API Lambda and the rest to the web Lambda.

terraform {
  required_version = ">= 1.9"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

variable "name" {
  description = "Prefix for every resource, such as acme-dev."
  type        = string
}

variable "web_zip" {
  description = "The web app's package. See references/serverless.md."
  type        = string
}

variable "api" {
  description = "The API's package and settings. Any Lambda runtime works."
  type = object({
    zip         = string
    runtime     = string
    handler     = string
    memory      = optional(number, 512)
    environment = optional(map(string), {})
    policy_json = optional(string)
  })
}

variable "static_paths" {
  description = "Paths served from S3: the build's assets and each file in public/."
  type        = list(string)
  default     = ["/assets/*", "/favicon.svg"]
}

variable "domain" {
  description = "The site's own domain and its us-east-1 certificate. Null uses the CloudFront address."
  type        = object({ name = string, certificate_arn = string })
  default     = null
}

data "aws_region" "current" {}

locals {
  stage        = "live"
  gateway_host = "${aws_api_gateway_rest_api.app.id}.execute-api.${data.aws_region.current.region}.amazonaws.com"
}

# ------------------------------------------------------------ The two Lambdas

data "aws_iam_policy_document" "lambda_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lambda" {
  for_each           = toset(["web", "api"])
  name               = "${var.name}-${each.key}"
  assume_role_policy = data.aws_iam_policy_document.lambda_trust.json
}

resource "aws_iam_role_policy_attachment" "logs" {
  for_each   = aws_iam_role.lambda
  role       = each.value.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

# Only the API reaches the database. The web Lambda can write its logs, no more.
resource "aws_iam_role_policy" "api" {
  count  = var.api.policy_json == null ? 0 : 1
  name   = "api"
  role   = aws_iam_role.lambda["api"].id
  policy = var.api.policy_json
}

resource "aws_cloudwatch_log_group" "lambda" {
  for_each          = toset(["web", "api"])
  name              = "/aws/lambda/${var.name}-${each.key}"
  retention_in_days = 30
}

resource "aws_lambda_function" "web" {
  function_name    = "${var.name}-web"
  role             = aws_iam_role.lambda["web"].arn
  runtime          = "nodejs26.x"
  architectures    = ["arm64"]
  handler          = "handler.handler"
  filename         = var.web_zip
  source_code_hash = filebase64sha256(var.web_zip)
  memory_size      = 1024
  timeout          = 29

  environment {
    variables = {
      NODE_ENV = "production"
      API_URL  = "https://${local.gateway_host}/${local.stage}"
    }
  }

  depends_on = [aws_cloudwatch_log_group.lambda, aws_iam_role_policy_attachment.logs]
}

resource "aws_lambda_function" "api" {
  function_name    = "${var.name}-api"
  role             = aws_iam_role.lambda["api"].arn
  runtime          = var.api.runtime
  architectures    = ["arm64"]
  handler          = var.api.handler
  filename         = var.api.zip
  source_code_hash = filebase64sha256(var.api.zip)
  memory_size      = var.api.memory
  timeout          = 29 # API Gateway stops waiting after 29 seconds.

  environment {
    variables = var.api.environment
  }

  depends_on = [aws_cloudwatch_log_group.lambda, aws_iam_role_policy_attachment.logs]
}

# -------------------------------------------------------- REST API Gateway

resource "aws_api_gateway_rest_api" "app" {
  name                     = var.name
  minimum_compression_size = "1024"

  endpoint_configuration {
    types = ["REGIONAL"]
  }
}

# /v1/... goes to the API.
resource "aws_api_gateway_resource" "v1" {
  rest_api_id = aws_api_gateway_rest_api.app.id
  parent_id   = aws_api_gateway_rest_api.app.root_resource_id
  path_part   = "v1"
}

resource "aws_api_gateway_resource" "v1_any" {
  rest_api_id = aws_api_gateway_rest_api.app.id
  parent_id   = aws_api_gateway_resource.v1.id
  path_part   = "{proxy+}"
}

# Every other path goes to the web app.
resource "aws_api_gateway_resource" "web_any" {
  rest_api_id = aws_api_gateway_rest_api.app.id
  parent_id   = aws_api_gateway_rest_api.app.root_resource_id
  path_part   = "{proxy+}"
}

locals {
  routes = {
    api      = { resource_id = aws_api_gateway_resource.v1_any.id, invoke_arn = aws_lambda_function.api.invoke_arn }
    web      = { resource_id = aws_api_gateway_resource.web_any.id, invoke_arn = aws_lambda_function.web.invoke_arn }
    web_home = { resource_id = aws_api_gateway_rest_api.app.root_resource_id, invoke_arn = aws_lambda_function.web.invoke_arn }
  }
}

resource "aws_api_gateway_method" "any" {
  for_each      = local.routes
  rest_api_id   = aws_api_gateway_rest_api.app.id
  resource_id   = each.value.resource_id
  http_method   = "ANY"
  authorization = "NONE" # The API checks the JWT itself.
}

resource "aws_api_gateway_integration" "lambda" {
  for_each                = local.routes
  rest_api_id             = aws_api_gateway_rest_api.app.id
  resource_id             = each.value.resource_id
  http_method             = aws_api_gateway_method.any[each.key].http_method
  type                    = "AWS_PROXY"
  integration_http_method = "POST"
  uri                     = each.value.invoke_arn
}

resource "aws_api_gateway_deployment" "app" {
  rest_api_id = aws_api_gateway_rest_api.app.id

  # A REST API serves a snapshot. Take a new one when a route changes.
  triggers = {
    routes = sha1(jsonencode([
      local.routes,
      aws_api_gateway_method.any,
      aws_api_gateway_integration.lambda,
    ]))
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_api_gateway_stage" "live" {
  rest_api_id   = aws_api_gateway_rest_api.app.id
  deployment_id = aws_api_gateway_deployment.app.id
  stage_name    = local.stage
}

resource "aws_lambda_permission" "gateway" {
  for_each = {
    web = aws_lambda_function.web.function_name
    api = aws_lambda_function.api.function_name
  }
  statement_id  = "AllowApiGateway"
  action        = "lambda:InvokeFunction"
  function_name = each.value
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.app.execution_arn}/*/*"
}

# ---------------------------------------------------------- Static files in S3

resource "aws_s3_bucket" "static" {
  bucket_prefix = "${var.name}-static-"
}

resource "aws_s3_bucket_public_access_block" "static" {
  bucket                  = aws_s3_bucket.static.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

data "aws_iam_policy_document" "static" {
  statement {
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.static.arn}/*"]
    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.site.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "static" {
  bucket = aws_s3_bucket.static.id
  policy = data.aws_iam_policy_document.static.json
}

# ---------------------------------------------------------------- CloudFront

data "aws_cloudfront_cache_policy" "disabled" {
  name = "Managed-CachingDisabled"
}

data "aws_cloudfront_cache_policy" "optimized" {
  name = "Managed-CachingOptimized"
}

data "aws_cloudfront_origin_request_policy" "all_except_host" {
  name = "Managed-AllViewerExceptHostHeader"
}

data "aws_cloudfront_response_headers_policy" "security" {
  name = "Managed-SecurityHeadersPolicy"
}

resource "aws_cloudfront_origin_access_control" "static" {
  name                              = "${var.name}-static"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# API Gateway sees its own host, so pass on the visitor's.
resource "aws_cloudfront_function" "forwarded_host" {
  name    = "${var.name}-forwarded-host"
  runtime = "cloudfront-js-2.0"
  publish = true
  code    = <<-EOT
    function handler(event) {
      var request = event.request;
      request.headers["x-forwarded-host"] = { value: request.headers.host.value };
      return request;
    }
  EOT
}

resource "aws_cloudfront_distribution" "site" {
  enabled         = true
  is_ipv6_enabled = true
  http_version    = "http2and3"
  comment         = var.name
  aliases         = var.domain == null ? [] : [var.domain.name]

  origin {
    origin_id   = "gateway"
    domain_name = local.gateway_host
    origin_path = "/${aws_api_gateway_stage.live.stage_name}"

    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "https-only"
      origin_ssl_protocols   = ["TLSv1.2"]
    }
  }

  origin {
    origin_id                = "static"
    domain_name              = aws_s3_bucket.static.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.static.id
  }

  # Pages and /v1. Never cached, because they can hold a user's data.
  default_cache_behavior {
    target_origin_id           = "gateway"
    viewer_protocol_policy     = "redirect-to-https"
    allowed_methods            = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods             = ["GET", "HEAD"]
    cache_policy_id            = data.aws_cloudfront_cache_policy.disabled.id
    origin_request_policy_id   = data.aws_cloudfront_origin_request_policy.all_except_host.id
    response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security.id

    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.forwarded_host.arn
    }
  }

  dynamic "ordered_cache_behavior" {
    for_each = var.static_paths
    content {
      path_pattern               = ordered_cache_behavior.value
      target_origin_id           = "static"
      viewer_protocol_policy     = "redirect-to-https"
      allowed_methods            = ["GET", "HEAD"]
      cached_methods             = ["GET", "HEAD"]
      compress                   = true
      cache_policy_id            = data.aws_cloudfront_cache_policy.optimized.id
      response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security.id
    }
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = var.domain == null
    acm_certificate_arn            = try(var.domain.certificate_arn, null)
    ssl_support_method             = var.domain == null ? null : "sni-only"
    minimum_protocol_version       = var.domain == null ? null : "TLSv1.2_2021"
  }
}

output "url" {
  value = "https://${var.domain == null ? aws_cloudfront_distribution.site.domain_name : var.domain.name}"
}

output "static_bucket" {
  value = aws_s3_bucket.static.id
}

output "distribution_id" {
  value = aws_cloudfront_distribution.site.id
}
