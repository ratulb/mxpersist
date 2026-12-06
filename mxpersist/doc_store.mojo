"""Typed document-store boundary (no I/O, no SQL).

`DBStore` owns connection/transaction execution. `DocStore` is the typed
document surface above it: one document, a keyset page, reverse links, and a
multi-op transaction. `mxdb-pg` implements this over Postgres; `mxcore` depends
on the trait and never sees SQL.

Reads hand back the parsed `XMLform` exactly once. Callers must `clone()` only
at an ownership boundary; copying an `XMLform` aliases its arena.
"""

from mxtree import XMLform

comptime DOC_PUT = "put"
comptime DOC_DEL = "del"


@fieldwise_init
struct GetReq(Copyable, Movable):
    var schema: String
    var doc: String
    var key: String


@fieldwise_init
struct ScanReq(Copyable, Movable):
    var schema: String
    var doc: String
    var after: String
    var has_after: Bool
    var limit: Int
    var bodies: Bool
    var max_bytes: Int


@fieldwise_init
struct RefReq(Copyable, Movable):
    var schema: String
    var doc: String
    var key: String
    var via: String
    var after: String
    var has_after: Bool
    var limit: Int
    var bodies: Bool
    var max_bytes: Int


struct DocRead(Movable):
    var found: Bool
    var rev: Int
    var body: Optional[XMLform]

    def __init__(out self):
        self.found = False
        self.rev = 0
        self.body = Optional[XMLform]()

    def __init__(out self, found: Bool, rev: Int, var body: Optional[XMLform]):
        self.found = found
        self.rev = rev
        self.body = body^


struct DocRow(Movable):
    var key: String
    var rev: Int
    var body: Optional[XMLform]

    def __init__(out self):
        self.key = String()
        self.rev = 0
        self.body = Optional[XMLform]()

    def __init__(out self, key: String, rev: Int, var body: Optional[XMLform]):
        self.key = key.copy()
        self.rev = rev
        self.body = body^


struct ScanPage(Movable):
    var more: Bool
    var next: Optional[String]
    var rows: List[DocRow]

    def __init__(out self):
        self.more = False
        self.next = Optional[String]()
        self.rows = List[DocRow]()

    def __init__(
        out self, more: Bool, var next: Optional[String], var rows: List[DocRow]
    ):
        self.more = more
        self.next = next^
        self.rows = rows^


struct TxnOp(Movable):
    var kind: String
    var doc: String
    var key: String
    var expect_rev: Int
    var blind: Bool
    var body: Optional[XMLform]

    def __init__(out self):
        self.kind = String(DOC_PUT)
        self.doc = String()
        self.key = String()
        self.expect_rev = 0
        self.blind = False
        self.body = Optional[XMLform]()

    def __init__(
        out self,
        kind: String,
        doc: String,
        key: String,
        expect_rev: Int,
        blind: Bool,
        var body: Optional[XMLform],
    ):
        self.kind = kind.copy()
        self.doc = doc.copy()
        self.key = key.copy()
        self.expect_rev = expect_rev
        self.blind = blind
        self.body = body^


struct TxnReq(Movable):
    var schema: String
    var ops: List[TxnOp]
    var idem_key: String
    var request_hash: String

    def __init__(out self):
        self.schema = String()
        self.ops = List[TxnOp]()
        self.idem_key = String()
        self.request_hash = String()

    def __init__(
        out self,
        schema: String,
        var ops: List[TxnOp],
        idem_key: String,
        request_hash: String,
    ):
        self.schema = schema.copy()
        self.ops = ops^
        self.idem_key = idem_key.copy()
        self.request_hash = request_hash.copy()


struct TxnResult(Movable):
    var revs: List[Int]

    def __init__(out self):
        self.revs = List[Int]()

    def __init__(out self, var revs: List[Int]):
        self.revs = revs^


trait DocStore:
    """Typed document operations over one resolved service namespace."""

    def get(mut self, req: GetReq, timeout_ms: Int) raises -> DocRead:
        ...

    def scan(mut self, req: ScanReq, timeout_ms: Int) raises -> ScanPage:
        ...

    def referrers(mut self, req: RefReq, timeout_ms: Int) raises -> ScanPage:
        ...

    def txn(mut self, req: TxnReq, timeout_ms: Int) raises -> TxnResult:
        ...
