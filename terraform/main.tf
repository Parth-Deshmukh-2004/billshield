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
        Action   = ["dynamodb:PutItem", "dynamodb:Query"]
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
