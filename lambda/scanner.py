"""BillShield read-only scanner for AWS Lambda.

Safety: this module only calls Describe/List APIs. It never deletes,
stops, releases, or modifies any resource. Cleanup is a separate,
approval-gated step that is intentionally not implemented here yet.
"""
import json
import os
from datetime import datetime, timedelta, timezone
from decimal import Decimal


def _finding(kind, resource_id, detail, monthly_risk, why):
    return {
        "type": kind,
        "resource_id": resource_id,
        "detail": detail,
        "estimated_monthly_risk_usd": monthly_risk,
        "why_it_costs": why,
        "status": "OPEN",
    }


def scan_nat_gateways(ec2):
    findings = []
    response = ec2.describe_nat_gateways(
        Filter=[{"Name": "state", "Values": ["available"]}]
    )
    for nat in response.get("NatGateways", []):
        findings.append(_finding(
            "NAT_GATEWAY_RUNNING",
            nat["NatGatewayId"],
            "NAT Gateway is available and billed hourly",
            32.0,
            "NAT Gateway charges hourly even when no traffic passes. "
            "Students often create it for VPC practice and forget it.",
        ))
    return findings


def scan_unattached_volumes(ec2):
    findings = []
    response = ec2.describe_volumes(
        Filters=[{"Name": "status", "Values": ["available"]}]
    )
    for volume in response.get("Volumes", []):
        size = volume.get("Size", 0)
        findings.append(_finding(
            "UNATTACHED_EBS_VOLUME",
            volume["VolumeId"],
            f"{size} GB {volume.get('VolumeType', '')} volume not attached",
            round(size * 0.10, 2),
            "EBS charges for storage even when detached from an instance.",
        ))
    return findings


def scan_unassociated_addresses(ec2):
    findings = []
    for address in ec2.describe_addresses().get("Addresses", []):
        if "AssociationId" not in address:
            findings.append(_finding(
                "UNASSOCIATED_ELASTIC_IP",
                address.get("AllocationId", address.get("PublicIp", "unknown")),
                f"Elastic IP {address.get('PublicIp', '')} is not associated",
                3.6,
                "Idle public IPv4 addresses can create hourly charges.",
            ))
    return findings


def scan_old_snapshots(ec2, owner_id, days=90):
    findings = []
    cutoff = datetime.now(timezone.utc) - timedelta(days=days)
    response = ec2.describe_snapshots(OwnerIds=[owner_id])
    for snap in response.get("Snapshots", []):
        start = snap.get("StartTime")
        if start and start < cutoff:
            findings.append(_finding(
                "OLD_SNAPSHOT",
                snap["SnapshotId"],
                f"Snapshot older than {days} days, {snap.get('VolumeSize', 0)} GB",
                round(snap.get("VolumeSize", 0) * 0.05, 2),
                "Snapshot storage accumulates silently over time.",
            ))
    return findings


def scan_stopped_instances(ec2):
    findings = []
    response = ec2.describe_instances(
        Filters=[{"Name": "instance-state-name", "Values": ["stopped"]}]
    )
    for reservation in response.get("Reservations", []):
        for instance in reservation.get("Instances", []):
            findings.append(_finding(
                "STOPPED_EC2_REVIEW",
                instance["InstanceId"],
                f"{instance.get('InstanceType', '')} instance is stopped",
                0.0,
                "Stopped EC2 does not charge compute, but attached EBS still charges.",
            ))
    return findings


def run_scan(ec2, owner_id):
    findings = []
    findings += scan_nat_gateways(ec2)
    findings += scan_unattached_volumes(ec2)
    findings += scan_unassociated_addresses(ec2)
    findings += scan_old_snapshots(ec2, owner_id)
    findings += scan_stopped_instances(ec2)
    return findings


def save_findings(table, findings, region):
    """Save findings to DynamoDB. Table is injected for easy mock testing."""
    now = datetime.now(timezone.utc).isoformat()
    for finding in findings:
        item = dict(finding)
        item["estimated_monthly_risk_usd"] = Decimal(str(item["estimated_monthly_risk_usd"]))
        item["region"] = region
        item["last_seen_at"] = now
        table.put_item(Item=item)
    return len(findings)


def clear_resolved_findings(table, findings):
    """Remove DynamoDB findings that are no longer present in this scan."""
    current_ids = {f["resource_id"] for f in findings}
    removed = 0
    response = table.scan(ProjectionExpression="resource_id")
    for item in response.get("Items", []):
        resource_id = item.get("resource_id")
        if resource_id and resource_id not in current_ids:
            table.delete_item(Key={"resource_id": resource_id})
            removed += 1
    return removed


def send_alert(sns, topic_arn, findings, total):
    """Publish one SNS summary alert. No alert when there is no waste."""
    if not topic_arn or not findings:
        return False
    lines = [
        "BillShield found AWS resources that may be wasting money.",
        f"Findings: {len(findings)}",
        f"Estimated monthly risk: ${total}",
        "",
    ]
    for finding in findings:
        lines.append(
            f"- {finding['type']} {finding['resource_id']}: "
            f"{finding['detail']} (about ${finding['estimated_monthly_risk_usd']}/month)"
        )
    lines += ["", "Nothing was deleted. Review each resource before cleanup."]
    sns.publish(
        TopicArn=topic_arn,
        Subject="BillShield: AWS waste found",
        Message="\n".join(lines),
    )
    return True


def lambda_handler(event, context):
    import boto3

    region = os.environ.get("AWS_REGION", "ap-south-1")
    ec2 = boto3.client("ec2", region_name=region)
    sts = boto3.client("sts", region_name=region)
    owner_id = sts.get_caller_identity()["Account"]
    findings = run_scan(ec2, owner_id)
    total = round(sum(f["estimated_monthly_risk_usd"] for f in findings), 2)

    saved = 0
    resolved_removed = 0
    table_name = os.environ.get("FINDINGS_TABLE")
    if table_name:
        table = boto3.resource("dynamodb", region_name=region).Table(table_name)
        saved = save_findings(table, findings, region)
        resolved_removed = clear_resolved_findings(table, findings)

    alert_sent = send_alert(
        boto3.client("sns", region_name=region),
        os.environ.get("ALERT_TOPIC_ARN"),
        findings,
        total,
    )
    result = {
        "region": region,
        "finding_count": len(findings),
        "estimated_monthly_risk_usd": total,
        "findings": findings,
        "saved_to_dynamodb": saved,
        "resolved_removed": resolved_removed,
        "alert_sent": alert_sent,
        "note": "Read-only scan. Nothing was deleted or modified.",
    }
    print(json.dumps(result))
    return {"statusCode": 200, "body": json.dumps(result)}
