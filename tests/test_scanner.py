import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lambda"))
import scanner


class FakeEC2:
    def describe_nat_gateways(self, Filter):
        return {"NatGateways": [{"NatGatewayId": "nat-123"}]}

    def describe_volumes(self, Filters):
        return {"Volumes": [{"VolumeId": "vol-123", "Size": 20, "VolumeType": "gp3"}]}

    def describe_addresses(self):
        return {"Addresses": [
            {"AllocationId": "eipalloc-1", "PublicIp": "1.2.3.4"},
            {"AllocationId": "eipalloc-2", "PublicIp": "5.6.7.8", "AssociationId": "eipassoc-1"},
        ]}

    def describe_snapshots(self, OwnerIds):
        old = datetime.now(timezone.utc) - timedelta(days=120)
        new = datetime.now(timezone.utc) - timedelta(days=2)
        return {"Snapshots": [
            {"SnapshotId": "snap-old", "StartTime": old, "VolumeSize": 10},
            {"SnapshotId": "snap-new", "StartTime": new, "VolumeSize": 10},
        ]}

    def describe_instances(self, Filters):
        return {"Reservations": [{"Instances": [
            {"InstanceId": "i-123", "InstanceType": "t3.micro"}
        ]}]}


def test_run_scan_finds_only_risky_resources():
    findings = scanner.run_scan(FakeEC2(), owner_id="123456789012")
    ids = {f["resource_id"] for f in findings}
    assert ids == {"nat-123", "vol-123", "eipalloc-1", "snap-old", "i-123"}
    assert all(f["status"] == "OPEN" for f in findings)


if __name__ == "__main__":
    test_run_scan_finds_only_risky_resources()
    print("scanner test passed")
