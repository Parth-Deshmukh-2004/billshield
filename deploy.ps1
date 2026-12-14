$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
if (-not (Get-Command aws -ErrorAction SilentlyContinue)) { throw "Install AWS CLI first" }
if (-not (Get-Command terraform -ErrorAction SilentlyContinue)) { throw "Install Terraform first" }
aws sts get-caller-identity | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Run aws configure first" }
$Email = Read-Host "Alert email"
$SecureToken = Read-Host "Create cleanup token/password" -AsSecureString
$env:TF_VAR_cleanup_token = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($SecureToken))
Set-Location terraform
terraform init
terraform apply -var="alert_email=$Email"
$ApiUrl = terraform output -raw findings_api_url
Set-Location ..
"window.BILLSHIELD_API_URL = `"$ApiUrl`";" | Set-Content config.js
Write-Host "BillShield deployed. Confirm SNS email, then open index.html or publish your fork with GitHub Pages."
Write-Host "Findings API: $ApiUrl"
