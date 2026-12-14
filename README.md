# BillShield — AWS Cost & Cleanup Guardian

Student-first AWS bill guard that translates cloud waste into simple danger warnings and approval-based cleanup, before practice labs become surprise bills.

Live dashboard: https://parth-deshmukh-2004.github.io/billshield/  
Manual: [MANUAL.md](MANUAL.md)  
Builder Center article: https://builder.aws.com/content/3NQuDJCKkyqN303r6P0oHGcjb10/i-built-billshield-a-student-first-aws-cost-and-cleanup-guardian

## What it does
BillShield scans an AWS account daily for resources students commonly forget:
- NAT Gateways running hourly
- Unattached EBS volumes
- Unassociated Elastic IPs
- Old snapshots
- Stopped EC2 instances for review

Findings are saved to DynamoDB, shown on the dashboard, and sent as an SNS email alert when waste is found. Resolved findings are removed after a later scan no longer sees them.

## Architecture
```text
EventBridge daily
  -> Lambda scanner (Python/boto3, read-only IAM role)
  -> DynamoDB findings + SNS alert
  -> API Gateway HTTP API -> API Lambda
  -> GitHub Pages dashboard
  -> Cleanup Lambda (separate limited-delete IAM role)
```

Terraform creates the serverless infrastructure. BillShield itself creates no always-on EC2, NAT Gateway, ALB, RDS, or EKS resources, so running cost is near $0 at student usage.

## Safety design
- Scanner role is read-only; it cannot delete resources.
- Cleanup uses a separate limited-delete role.
- Nothing auto-deletes.
- Cleanup requires a private token and typing the exact resource ID.
- Cleanup checks the DynamoDB finding exists and rechecks live resource state before deleting.
- Current cleanup supports unattached EBS volumes, unassociated Elastic IPs, and old snapshots.
- NAT Gateway and EC2 cleanup are intentionally excluded in the first version.
- Never commit AWS keys or the cleanup token.

## Easy deploy
Prerequisites: AWS account, Budget alert, AWS CLI configured, Terraform, and Git.

```bash
git clone https://github.com/Parth-Deshmukh-2004/billshield.git
cd billshield
./deploy.sh        # Linux/macOS
# Windows PowerShell: .\deploy.ps1
```

The script asks for alert email and cleanup token, checks AWS CLI login, runs Terraform, and writes your findings API URL to `config.js`. Confirm the SNS subscription email after deployment. Publish your fork with GitHub Pages or open `index.html` locally.

Each user deploys BillShield in their own AWS account. Nobody shares AWS keys with the public dashboard.

## Daily use
- EventBridge runs the scanner automatically once daily.
- Manual instant scan:
```bash
aws lambda invoke --function-name billshield-scanner --region ap-south-1 out.json
cat out.json
```
Windows CMD: `type out.json`
- Refresh the dashboard to see findings.
- Approve cleanup only for resources you are sure are unused.

## Project structure
```text
index.html              Dashboard
config.js               Findings API URL
sample-findings.json    Sample payload for demo/fallback
lambda/scanner.py       Read-only waste scanner
lambda/api.py           Read-only findings API
lambda/cleanup.py       Approval cleanup Lambda
terraform/main.tf       AWS infrastructure
tests/                  Mock scanner and cleanup tests
deploy.sh               Linux/macOS deploy script
deploy.ps1              Windows PowerShell deploy script
MANUAL.md               Full user manual
```

## Tests
```bash
python3 tests/test_scanner.py
python3 tests/test_cleanup.py
cd terraform && terraform validate
```

## Current status
- Deployed in the author's AWS account in `ap-south-1` on 14 Dec 2026.
- Dashboard connected to the real findings API.
- Detection tested with a temporary 1 GB unattached EBS volume.
- Resolved-finding cleanup verified: rerun returned `finding_count: 0` and `resolved_removed: 1`.
- Approval cleanup Lambda implemented with token, exact-ID confirmation, finding lookup, and live state recheck.

## Remove BillShield
Set the same `TF_VAR_cleanup_token`, then:
```bash
cd terraform
terraform destroy -var="alert_email=you@email.com"
```

## Roadmap
- Tag-based lab/protected resource identification
- Hindi/Marathi alerts
- Bash local scan version
- Budget alert created by Terraform
