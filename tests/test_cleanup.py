import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lambda"))
import cleanup

class FakeEC2:
    def __init__(self): self.deleted=[]
    def describe_volumes(self, VolumeIds): return {"Volumes":[{"State":"available"}]}
    def delete_volume(self, VolumeId): self.deleted.append(VolumeId)
    def describe_addresses(self, AllocationIds): return {"Addresses":[{}]}
    def release_address(self, AllocationId): self.deleted.append(AllocationId)

def test_cleanup_only_supported_unattached():
    ec2=FakeEC2()
    ok,msg=cleanup.cleanup_resource(ec2,{"type":"UNATTACHED_EBS_VOLUME","resource_id":"vol-1"})
    assert ok and ec2.deleted==["vol-1"]
    ok,msg=cleanup.cleanup_resource(ec2,{"type":"NAT_GATEWAY_RUNNING","resource_id":"nat-1"})
    assert not ok

if __name__=="__main__":
    test_cleanup_only_supported_unattached(); print("cleanup test passed")
