#!/usr/bin/env bash
set -e
cd "$(dirname "$0")"
command -v aws >/dev/null || { echo "Install AWS CLI first"; exit 1; }
command -v terraform >/dev/null || { echo "Install Terraform first"; exit 1; }
aws sts get-caller-identity >/dev/null || { echo "Run aws configure first"; exit 1; }
read -p "Alert email: " EMAIL
read -s -p "Create cleanup token/password: " TF_VAR_cleanup_token; echo
export TF_VAR_cleanup_token
cd terraform
terraform init
terraform apply -var="alert_email=$EMAIL"
API_URL=$(terraform output -raw findings_api_url)
cd ..
printf 'window.BILLSHIELD_API_URL = "%s";\n' "$API_URL" > config.js
echo "BillShield deployed. Confirm SNS email, then open index.html or publish your fork with GitHub Pages."
echo "Findings API: $API_URL"
