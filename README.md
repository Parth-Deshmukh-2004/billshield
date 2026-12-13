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
