# BillShield Phase 2 Terraform DRAFT — review before any apply.
# Creates only serverless/pay-per-use resources. No EC2/NAT/ALB/RDS/EKS.
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.0"
    }
  }
}

variable "region" {
  default = "ap-south-1"
}
variable "alert_email" {
  description = "Email for SNS alerts"
  type        = string
}

provider "aws" {
  region = var.region
}

resource "aws_dynamodb_table" "findings" {
  name         = "billshield-findings"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "resource_id"
  attribute {
    name = "resource_id"
    type = "S"
  }
}

resource "aws_sns_topic" "alerts" {
  name = "billshield-alerts"
}

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

resource "aws_iam_role" "scanner" {
  name = "billshield-scanner-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# Read-only scan policy: Describe/List only. No delete/stop/release actions.
resource "aws_iam_role_policy" "scanner_readonly" {
  role = aws_iam_role.scanner.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ec2:DescribeNatGateways", "ec2:DescribeVolumes",
          "ec2:DescribeAddresses", "ec2:DescribeSnapshots",
          "ec2:DescribeInstances", "sts:GetCallerIdentity"
        ]
        Resource = "*"
      },
      {
        Effect   = "Allow"
        Action   = ["dynamodb:PutItem", "dynamodb:Query", "dynamodb:Scan", "dynamodb:DeleteItem"]
        Resource = aws_dynamodb_table.findings.arn
      },
      {
        Effect   = "Allow"
        Action   = ["sns:Publish"]
        Resource = aws_sns_topic.alerts.arn
      },
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "arn:aws:logs:*:*:*"
      }
    ]
  })
}

data "archive_file" "scanner_zip" {
  type        = "zip"
  source_file = "${path.module}/../lambda/scanner.py"
  output_path = "${path.module}/scanner.zip"
}

resource "aws_lambda_function" "scanner" {
  function_name    = "billshield-scanner"
  role             = aws_iam_role.scanner.arn
  handler          = "scanner.lambda_handler"
  runtime          = "python3.12"
  filename         = data.archive_file.scanner_zip.output_path
  source_code_hash = data.archive_file.scanner_zip.output_base64sha256
  timeout          = 60
  memory_size      = 256
  environment {
    variables = {
      FINDINGS_TABLE  = aws_dynamodb_table.findings.name
      ALERT_TOPIC_ARN = aws_sns_topic.alerts.arn
    }
  }
}

resource "aws_cloudwatch_event_rule" "daily" {
  name                = "billshield-daily-scan"
  schedule_expression = "rate(1 day)"
}

resource "aws_cloudwatch_event_target" "scanner" {
  rule = aws_cloudwatch_event_rule.daily.name
  arn  = aws_lambda_function.scanner.arn
}

resource "aws_lambda_permission" "eventbridge" {
  statement_id  = "AllowEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.scanner.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.daily.arn
}

output "scanner_function" {
  value = aws_lambda_function.scanner.function_name
}
output "findings_table" {
  value = aws_dynamodb_table.findings.name
}

# Phase 5: read-only dashboard API (API Gateway HTTP API -> Lambda -> DynamoDB)
resource "aws_iam_role" "api" {
  name = "billshield-api-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "api_readonly" {
  role = aws_iam_role.api.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["dynamodb:Scan"]
        Resource = aws_dynamodb_table.findings.arn
      },
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "arn:aws:logs:*:*:*"
      }
    ]
  })
}

data "archive_file" "api_zip" {
  type        = "zip"
  source_file = "${path.module}/../lambda/api.py"
  output_path = "${path.module}/api.zip"
}

resource "aws_lambda_function" "api" {
  function_name    = "billshield-api"
  role             = aws_iam_role.api.arn
  handler          = "api.lambda_handler"
  runtime          = "python3.12"
  filename         = data.archive_file.api_zip.output_path
  source_code_hash = data.archive_file.api_zip.output_base64sha256
  timeout          = 15
  memory_size      = 128
  environment {
    variables = {
      FINDINGS_TABLE = aws_dynamodb_table.findings.name
    }
  }
}

resource "aws_apigatewayv2_api" "findings" {
  name          = "billshield-api"
  protocol_type = "HTTP"
  cors_configuration {
    allow_origins = ["*"]
    allow_methods = ["GET", "POST", "OPTIONS"]
    allow_headers = ["content-type", "x-cleanup-token"]
  }
}

resource "aws_apigatewayv2_integration" "api" {
  api_id                 = aws_apigatewayv2_api.findings.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.api.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "findings" {
  api_id    = aws_apigatewayv2_api.findings.id
  route_key = "GET /findings"
  target    = "integrations/${aws_apigatewayv2_integration.api.id}"
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.findings.id
  name        = "$default"
  auto_deploy = true
}

resource "aws_lambda_permission" "apigateway" {
  statement_id  = "AllowAPIGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.api.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.findings.execution_arn}/*/*"
}

output "findings_api_url" {
  value = "${aws_apigatewayv2_api.findings.api_endpoint}/findings"
}


variable "cleanup_token" {
  description = "Secret token required for approval cleanup"
  type        = string
  sensitive   = true
}

resource "aws_iam_role" "cleanup" {
  name = "billshield-cleanup-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "cleanup_limited" {
  role = aws_iam_role.cleanup.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ec2:DescribeVolumes", "ec2:DeleteVolume",
          "ec2:DescribeAddresses", "ec2:ReleaseAddress",
          "ec2:DescribeSnapshots", "ec2:DeleteSnapshot"
        ]
        Resource = "*"
      },
      {
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:DeleteItem"]
        Resource = aws_dynamodb_table.findings.arn
      },
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "arn:aws:logs:*:*:*"
      }
    ]
  })
}

data "archive_file" "cleanup_zip" {
  type        = "zip"
  source_file = "${path.module}/../lambda/cleanup.py"
  output_path = "${path.module}/cleanup.zip"
}

resource "aws_lambda_function" "cleanup" {
  function_name    = "billshield-cleanup"
  role             = aws_iam_role.cleanup.arn
  handler          = "cleanup.lambda_handler"
  runtime          = "python3.12"
  filename         = data.archive_file.cleanup_zip.output_path
  source_code_hash = data.archive_file.cleanup_zip.output_base64sha256
  timeout          = 30
  memory_size      = 128
  environment {
    variables = {
      FINDINGS_TABLE = aws_dynamodb_table.findings.name
      CLEANUP_TOKEN  = var.cleanup_token
    }
  }
}

resource "aws_apigatewayv2_integration" "cleanup" {
  api_id                 = aws_apigatewayv2_api.findings.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.cleanup.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "cleanup" {
  api_id    = aws_apigatewayv2_api.findings.id
  route_key = "POST /cleanup"
  target    = "integrations/${aws_apigatewayv2_integration.cleanup.id}"
}

resource "aws_lambda_permission" "cleanup_apigateway" {
  statement_id  = "AllowCleanupAPIGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.cleanup.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.findings.execution_arn}/*/*"
}

output "cleanup_api_url" {
  value = "${aws_apigatewayv2_api.findings.api_endpoint}/cleanup"
}
