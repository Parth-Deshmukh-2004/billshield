# BillShield — AWS Cost & Cleanup Guardian

Student-first AWS bill guard that translates cloud waste into simple danger warnings and approval-based cleanup, before practice labs become surprise bills.

## Phase 1 (current)
Local dashboard prototype with clearly labelled sample data:
- Waste detector cards and findings
- Plain-language explanation for each finding
- Approval-based cleanup interaction (demo only, deletes nothing)
- Practice-session guard timer (demo)

Open `index.html` in a browser.

## Planned architecture
EventBridge daily scan → Lambda (Python/boto3) → DynamoDB findings → SNS alert → Amplify dashboard (API Gateway + Lambda) → approval cleanup → S3 weekly report. Terraform creates infra; IAM scan role read-only, cleanup role limited to approved resources. Docker + Jenkins/GitHub Actions pipeline; Linux Bash local scan version.

Cost design: serverless, near $0 at student scale. No always-on EC2/NAT/ALB/RDS/EKS created by BillShield itself.

## Safety
- Sample data is labelled SAMPLE.
- Nothing auto-deletes. Cleanup requires explicit approval.
- Never commit AWS keys. Use IAM roles.

## Phase 2 — scanner + Terraform draft
- `lambda/scanner.py`: read-only boto3 scanner (Describe/List only, deletes nothing)
- `terraform/main.tf`: DynamoDB, SNS, Lambda, EventBridge daily, read-only IAM draft
- `tests/test_scanner.py`: mock test

## Phase 3 — dashboard data connection
- `sample-findings.json`: scanner-shaped sample payload
- `config.js`: set `BILLSHIELD_API_URL` after API deployment; empty uses sample data
- `lambda/api.py`: read-only GET findings API draft for API Gateway + DynamoDB
- Dashboard fetches API/sample JSON and falls back to embedded sample data on `file://`

Repo: https://github.com/Parth-Deshmukh-2004/billshield

## Phase 4 — save findings + alert (local, not deployed)
- Scanner saves each finding to DynamoDB when `FINDINGS_TABLE` is set, with region and `last_seen_at`.
- Scanner publishes one SNS summary alert when `ALERT_TOPIC_ARN` is set and waste is found; no alert when clean.
- Scanner still deletes/modifies nothing. Mock tests cover save + alert.
- Terraform validation fix is included locally; AWS deployment still requires review, Budget alert, and explicit approval.

## Phase 5 — dashboard API infrastructure (local, not deployed)
- Terraform adds API Gateway HTTP API `GET /findings` -> API Lambda -> DynamoDB Scan.
- API IAM role is read-only (`dynamodb:Scan` on findings table + logs).
- Terraform output `findings_api_url` is the URL to paste into `config.js` after deployment.
- Validated locally with `terraform validate`; no AWS deployment yet.

## Deployed — 14 Dec 2026
- Terraform apply created 17 resources in ap-south-1.
- Findings API: https://fxwmevzrg6.execute-api.ap-south-1.amazonaws.com/findings
- First scanner run returned finding_count 0, saved_to_dynamodb 0, alert_sent false.
- Dashboard config now points to the real API; cleanup remains demo-only.

- Scanner now removes resolved findings from DynamoDB when a later scan no longer sees them.

## Phase 6 — approval cleanup (local, not deployed)
- Cleanup Lambda deletes only one approved unattached EBS, unassociated Elastic IP, or old snapshot.
- Requires private cleanup token, exact resource ID confirmation, DynamoDB finding lookup, and live state recheck.
- NAT Gateway and EC2 cleanup intentionally excluded in first version.

## Easy deploy
Prerequisites: AWS account, Budget alert, AWS CLI configured, Terraform, Git.
```bash
git clone https://github.com/Parth-Deshmukh-2004/billshield.git
cd billshield
./deploy.sh        # Linux/macOS
# Windows PowerShell: .\deploy.ps1
```
Script asks alert email + cleanup token, runs Terraform, writes your API URL to config.js. Confirm SNS email after deploy. Publish your fork with GitHub Pages or open index.html locally.
Remove: `cd terraform && terraform destroy -var="alert_email=you@email.com"` with same cleanup token environment variable set.

Full guide: [MANUAL.md](MANUAL.md)
