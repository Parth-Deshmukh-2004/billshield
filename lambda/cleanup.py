"""BillShield approval cleanup Lambda.

Deletes only one approved finding after token check, DynamoDB finding
lookup, and live resource-state recheck. Supported first: unattached EBS,
unassociated Elastic IP, old snapshot. NAT/EC2 are intentionally excluded.
"""
import hmac
import json
import os


def _response(status, payload):
    return {
        "statusCode": status,
        "headers": {
            "Content-Type": "application/json",
            "Access-Control-Allow-Origin": "*",
            "Access-Control-Allow-Headers": "content-type,x-cleanup-token",
            "Access-Control-Allow-Methods": "POST,OPTIONS",
        },
        "body": json.dumps(payload),
    }


def cleanup_resource(ec2, finding):
    kind = finding.get("type")
    resource_id = finding.get("resource_id")
    if kind == "UNATTACHED_EBS_VOLUME":
        volumes = ec2.describe_volumes(VolumeIds=[resource_id]).get("Volumes", [])
        if not volumes or volumes[0].get("State") != "available":
            return False, "Volume is no longer unattached"
        ec2.delete_volume(VolumeId=resource_id)
        return True, "Deleted unattached EBS volume"
    if kind == "UNASSOCIATED_ELASTIC_IP":
        addresses = ec2.describe_addresses(AllocationIds=[resource_id]).get("Addresses", [])
        if not addresses or "AssociationId" in addresses[0]:
            return False, "Elastic IP is no longer unassociated"
        ec2.release_address(AllocationId=resource_id)
        return True, "Released unassociated Elastic IP"
    if kind == "OLD_SNAPSHOT":
        snapshots = ec2.describe_snapshots(SnapshotIds=[resource_id]).get("Snapshots", [])
        if not snapshots:
            return False, "Snapshot no longer exists"
        ec2.delete_snapshot(SnapshotId=resource_id)
        return True, "Deleted old snapshot"
    return False, "Cleanup not supported for this finding type yet"


def lambda_handler(event, context):
    import boto3

    headers = {str(k).lower(): v for k, v in (event.get("headers") or {}).items()}
    expected = os.environ.get("CLEANUP_TOKEN", "")
    supplied = headers.get("x-cleanup-token", "")
    if not expected or not hmac.compare_digest(supplied, expected):
        return _response(401, {"ok": False, "error": "Invalid cleanup token"})

    try:
        body = json.loads(event.get("body") or "{}")
    except json.JSONDecodeError:
        return _response(400, {"ok": False, "error": "Invalid JSON"})
    resource_id = body.get("resource_id")
    if not resource_id or body.get("confirm") != resource_id:
        return _response(400, {"ok": False, "error": "Type exact resource_id to confirm"})

    region = os.environ.get("AWS_REGION", "ap-south-1")
    table = boto3.resource("dynamodb", region_name=region).Table(os.environ["FINDINGS_TABLE"])
    finding = table.get_item(Key={"resource_id": resource_id}).get("Item")
    if not finding:
        return _response(404, {"ok": False, "error": "Finding not found; run scan first"})

    ec2 = boto3.client("ec2", region_name=region)
    deleted, message = cleanup_resource(ec2, finding)
    if deleted:
        table.delete_item(Key={"resource_id": resource_id})
    print(json.dumps({"cleanup": resource_id, "deleted": deleted, "message": message}))
    return _response(200 if deleted else 409, {"ok": deleted, "message": message, "resource_id": resource_id})
