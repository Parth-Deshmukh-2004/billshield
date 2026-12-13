"""BillShield dashboard API Lambda (Phase 3 draft).

GET /findings -> reads findings from DynamoDB and returns JSON for the
dashboard. Read-only: this API never deletes or modifies resources.
Approval/cleanup endpoints are intentionally not implemented yet.
"""
import json
import os
from decimal import Decimal


class DecimalEncoder(json.JSONEncoder):
    def default(self, obj):
        if isinstance(obj, Decimal):
            return float(obj)
        return super().default(obj)


def _response(status, payload):
    return {
        "statusCode": status,
        "headers": {
            "Content-Type": "application/json",
            "Access-Control-Allow-Origin": "*",
        },
        "body": json.dumps(payload, cls=DecimalEncoder),
    }


def list_findings(table):
    items = table.scan().get("Items", [])
    total = round(sum(float(i.get("estimated_monthly_risk_usd", 0)) for i in items), 2)
    return {
        "sample": False,
        "finding_count": len(items),
        "estimated_monthly_risk_usd": total,
        "findings": items,
    }


def lambda_handler(event, context):
    import boto3

    table_name = os.environ["FINDINGS_TABLE"]
    table = boto3.resource("dynamodb").Table(table_name)
    return _response(200, list_findings(table))
