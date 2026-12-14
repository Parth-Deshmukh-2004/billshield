# BillShield User Manual

## What it does
Scans your AWS account daily for waste — NAT Gateway, unattached EBS, unassociated Elastic IP, old snapshots, stopped EC2. Shows findings on dashboard, sends SNS email alert, deletes only after your approval.

## Before deploy
- AWS account
- Budget alert created
- AWS CLI configured: `aws configure`
- Terraform and Git installed
- Never share AWS keys or cleanup token

## Deploy
```bash
git clone https://github.com/Parth-Deshmukh-2004/billshield.git
cd billshield
./deploy.sh
```
Windows PowerShell: `.\deploy.ps1`

Enter alert email and create cleanup token/password. Confirm SNS subscription email after deployment.

## Dashboard
Open `index.html`, or publish your fork using GitHub Pages: Settings → Pages → Deploy from branch → `main` → `/ (root)`.

## Daily use
- Scanner runs automatically once daily through EventBridge.
- Manual instant scan:
```bash
aws lambda invoke --function-name billshield-scanner --region ap-south-1 out.json
cat out.json
```
Windows CMD: `type out.json`
- Refresh dashboard to see findings.
- Approve cleanup only for resources you are sure are unused.
- Enter cleanup token and exact resource ID.
- Current cleanup supports unattached EBS, unassociated Elastic IP, old snapshots. NAT/EC2 cleanup is intentionally not supported yet.

## Cost
Project itself is near $0/month at student usage: Lambda, DynamoDB pay-per-request, SNS, EventBridge, API Gateway, GitHub Pages. No always-on EC2/NAT/ALB/RDS.

## Remove BillShield
Set same `TF_VAR_cleanup_token`, then:
```bash
cd terraform
terraform destroy -var="alert_email=you@email.com"
```

## Safety
Scanner is read-only. Cleanup uses separate limited role, token, exact ID confirmation, finding lookup, and live state recheck. Nothing auto-deletes.
