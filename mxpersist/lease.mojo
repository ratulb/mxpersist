# `mxpersist::LeaseStore`: service-instance liveness contract.
#
# A lease is coordination state, not transport identity: the node table still
# supplies a URL and token. Times come from the store's own clock so hosts do
# not compare skewed local clocks.
from std.collections import List


struct LeaseRow(Copyable, Movable):
    var instance: String
    var node: String
    var service: String
    var base_url: String
    var status: String
    var lease_until_ms: Int
    var epoch: Int
    var updated_ms: Int

    def __init__(
        out self,
        instance: String,
        node: String,
        service: String,
        base_url: String,
        status: String,
        lease_until_ms: Int,
        epoch: Int,
        updated_ms: Int,
    ):
        self.instance = instance
        self.node = node
        self.service = service
        self.base_url = base_url
        self.status = status
        self.lease_until_ms = lease_until_ms
        self.epoch = epoch
        self.updated_ms = updated_ms


trait LeaseStore:
    """Renewable per-instance leases with epoch fencing."""

    def now_ms(mut self) raises -> Int:
        ...

    def acquire(
        mut self,
        instance: String,
        node: String,
        service: String,
        base_url: String,
        ttl_ms: Int,
    ) raises -> LeaseRow:
        ...

    def renew(mut self, instance: String, epoch: Int, ttl_ms: Int) raises -> Bool:
        ...

    def release(mut self, instance: String, epoch: Int) raises:
        ...

    def get(mut self, instance: String) raises -> Optional[LeaseRow]:
        ...

    def live(mut self) raises -> List[LeaseRow]:
        ...
