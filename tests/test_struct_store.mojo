from std.collections import Dict, List
from std.testing import assert_equal, assert_true

from mxtree import XMLform, canonical

from mxpersist.doc_store import (
    DOC_DEL,
    DOC_PUT,
    DocRead,
    DocStore,
    GetReq,
    RefReq,
    ScanPage,
    ScanReq,
    TxnReq,
    TxnResult,
)
from mxpersist.struct_schema import Key, Persistable, Link, Row
from mxpersist.struct_store import (
    delete_struct,
    get_struct,
    put_struct,
    struct_key,
)


@fieldwise_init
struct Customer(Persistable):
    comptime doc_name = String("customer")
    var id: Key[String]
    var name: String
    var age: Int
    var active: Bool

    @staticmethod
    def from_row(row: Row) raises -> Self:
        return Self(
            Key[String](row.text("id")),
            row.text("name"),
            row.int("age"),
            row.bool("active"),
        )


@fieldwise_init
struct Order(Persistable):
    comptime doc_name = String("order")
    var id: Key[String]
    var customer: Link[Customer]
    var total: Int

    @staticmethod
    def from_row(row: Row) raises -> Self:
        return Self(
            Key[String](row.text("id")),
            Link[Customer](row.text("customer")),
            row.int("total"),
        )


struct MemoryStore(DocStore, Movable):
    """One namespace, one document type: enough for the CRUD contract."""

    var bodies: Dict[String, String]
    var revs: Dict[String, Int]

    def __init__(out self):
        self.bodies = Dict[String, String]()
        self.revs = Dict[String, Int]()

    def get(mut self, req: GetReq, timeout_ms: Int) raises -> DocRead:
        _ = timeout_ms
        if req.key in self.bodies:
            return DocRead(
                True,
                self.revs[req.key],
                Optional[XMLform](XMLform.parse(self.bodies[req.key])),
            )
        return DocRead()

    def scan(mut self, req: ScanReq, timeout_ms: Int) raises -> ScanPage:
        _ = req
        _ = timeout_ms
        return ScanPage()

    def referrers(mut self, req: RefReq, timeout_ms: Int) raises -> ScanPage:
        _ = req
        _ = timeout_ms
        return ScanPage()

    def txn(mut self, req: TxnReq, timeout_ms: Int) raises -> TxnResult:
        _ = timeout_ms
        var out = TxnResult()
        for i in range(len(req.ops)):
            ref op = req.ops[i]
            if op.kind == DOC_PUT:
                var body = canonical(op.body.value().copy())
                var rev = 1
                if op.key in self.revs:
                    rev = self.revs[op.key] + 1
                    if (
                        op.expect_rev > 0
                        and op.expect_rev != self.revs[op.key]
                        and not op.blind
                    ):
                        raise Error("native: conflict: EXPECT_REV mismatch")
                elif op.expect_rev > 0 and not op.blind:
                    raise Error(
                        "native: conflict: EXPECT_REV=0 but document exists"
                    )
                self.revs[op.key] = rev
                self.bodies[op.key] = body
                out.revs.append(rev)
            elif op.kind == DOC_DEL:
                if op.key in self.bodies:
                    _ = self.bodies.pop(op.key)
                    _ = self.revs.pop(op.key)
                out.revs.append(0)
        return out^


def main() raises:
    var store = MemoryStore()
    var c = Customer(Key[String]("c1"), "Ann", 30, True)
    assert_equal(struct_key(c), "c1")
    var rev = put_struct(store, c^)
    assert_equal(rev, 1)
    assert_true("c1" in store.bodies)
    print("  ok   put inserts and returns the revision")

    var read = get_struct[MemoryStore, Customer](store, "c1")
    assert_true(read)
    var got = read.take()
    assert_equal(got.id.value, "c1")
    assert_equal(got.name, "Ann")
    assert_equal(got.age, 30)
    assert_true(got.active)
    print("  ok   get reconstructs the struct")

    var missing = get_struct[MemoryStore, Customer](store, "nope")
    assert_true(not missing)
    print("  ok   get of a missing key is empty")

    assert_equal(
        put_struct(
            store, Customer(Key[String]("c1"), "Ann B", 31, False), expect_rev=1
        ),
        2,
    )
    var after_opt = get_struct[MemoryStore, Customer](store, "c1")
    var after = after_opt.take()
    assert_equal(after.name, "Ann B")
    assert_equal(after.age, 31)
    print("  ok   CAS update bumps the revision")

    var conflict = False
    try:
        _ = put_struct(
            store, Customer(Key[String]("c1"), "Ann B", 31, False), expect_rev=1
        )
    except:
        conflict = True
    assert_true(conflict)
    print("  ok   stale EXPECT_REV is a conflict")

    var blind_rev = put_struct(
        store, Customer(Key[String]("c1"), "Blind", 1, True), blind=True
    )
    assert_equal(blind_rev, 3)
    print("  ok   blind upsert")

    var o_rev = put_struct(store, Order(Key[String]("o1"), Link[Customer]("c1"), 10))
    assert_equal(o_rev, 1)
    var o_read = get_struct[MemoryStore, Order](store, "o1")
    assert_true(o_read)
    var o_got = o_read.take()
    assert_equal(o_got.customer.key, "c1")
    assert_equal(o_got.total, 10)
    print("  ok   ref field round-trips through the store")

    assert_equal(delete_struct[MemoryStore, Customer](store, "c1"), 0)
    assert_true("c1" not in store.bodies)
    assert_true(not get_struct[MemoryStore, Customer](store, "c1"))
    print("  ok   delete removes the row")
    print("struct store tests passed")
