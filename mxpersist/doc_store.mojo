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


@fieldwise_init
struct ConvOpenReq(Copyable, Movable):
    var schema: String
    var doc: String
    var conv: String
    var actor: String
    var parent_conv: String
    var fork_seq: Int
    var now_ms: Int


@fieldwise_init
struct BlobPutReq(Copyable, Movable):
    var schema: String
    var doc: String
    var hash: String
    var bytes_hex: String
    var now_ms: Int


@fieldwise_init
struct AppendReq(Copyable, Movable):
    var schema: String
    var doc: String
    var conv: String
    var seq: Int
    var step: Int
    var role: String
    var tool_call_id: String
    var tool_name: String
    var content_text: String
    var has_text: Bool
    var content_ref: String
    var effect_id: String
    var attempt: Int
    var trigger_id: String
    var now_ms: Int


struct AppendResult(Movable):
    var status: String

    def __init__(out self):
        self.status = String()

    def __init__(out self, status: String):
        self.status = status.copy()


@fieldwise_init
struct RangeReq(Copyable, Movable):
    var schema: String
    var doc: String
    var conv: String
    var from_seq: Int
    var to_seq: Int


struct TranscriptRow(Movable):
    var seq: Int
    var step: Int
    var role: String
    var tool_call_id: Optional[String]
    var tool_name: Optional[String]
    var content_text: Optional[String]
    var content_ref: Optional[String]
    var content_hash: String
    var content_size: Int
    var effect_id: Optional[String]
    var attempt: Optional[Int]
    var chain_hash: String
    var trigger_id: Optional[String]

    def __init__(out self):
        self.seq = 0
        self.step = 0
        self.role = String()
        self.tool_call_id = Optional[String]()
        self.tool_name = Optional[String]()
        self.content_text = Optional[String]()
        self.content_ref = Optional[String]()
        self.content_hash = String()
        self.content_size = 0
        self.effect_id = Optional[String]()
        self.attempt = Optional[Int]()
        self.chain_hash = String()
        self.trigger_id = Optional[String]()

    def __init__(
        out self,
        seq: Int,
        step: Int,
        role: String,
        var tool_call_id: Optional[String],
        var tool_name: Optional[String],
        var content_text: Optional[String],
        var content_ref: Optional[String],
        content_hash: String,
        content_size: Int,
        var effect_id: Optional[String],
        var attempt: Optional[Int],
        chain_hash: String,
        var trigger_id: Optional[String],
    ):
        self.seq = seq
        self.step = step
        self.role = role.copy()
        self.tool_call_id = tool_call_id^
        self.tool_name = tool_name^
        self.content_text = content_text^
        self.content_ref = content_ref^
        self.content_hash = content_hash.copy()
        self.content_size = content_size
        self.effect_id = effect_id^
        self.attempt = attempt^
        self.chain_hash = chain_hash.copy()
        self.trigger_id = trigger_id^


struct TranscriptPage(Movable):
    var rows: List[TranscriptRow]

    def __init__(out self):
        self.rows = List[TranscriptRow]()

    def __init__(out self, var rows: List[TranscriptRow]):
        self.rows = rows^


@fieldwise_init
struct ChainHeadReq(Copyable, Movable):
    var schema: String
    var doc: String
    var conv: String
    var seq: Int


comptime TRANSCRIPT_MARKER_TEXT = (
    "previous turn faulted; rows above were not committed"
)


@fieldwise_init
struct ResyncReq(Copyable, Movable):
    var schema: String
    var doc: String
    var conv: String
    var next_seq: Int
    var trigger_id: String
    var marker_text: String


struct ResyncResult(Movable):
    # head_seq/marker_seq are -1 when absent.
    var head_seq: Int
    var marker_seq: Int
    var foreign_ahead: Bool

    def __init__(out self):
        self.head_seq = -1
        self.marker_seq = -1
        self.foreign_ahead = False

    def __init__(out self, head_seq: Int, marker_seq: Int, foreign_ahead: Bool):
        self.head_seq = head_seq
        self.marker_seq = marker_seq
        self.foreign_ahead = foreign_ahead


@fieldwise_init
struct BlobGetReq(Copyable, Movable):
    var schema: String
    var doc: String
    var hash: String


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

    # Transcript log + blob handles (step 2). Defaults raise "denied" so
    # existing implementations keep compiling; stores that support the
    # append-only log override them. Nullable fields use the conventions
    # documented on each request (empty string / negative = absent).

    def conv_open(mut self, req: ConvOpenReq, timeout_ms: Int) raises -> Bool:
        raise Error("denied: conv_open not supported by this DocStore")

    def blob_put(mut self, req: BlobPutReq, timeout_ms: Int) raises -> String:
        raise Error("denied: blob_put not supported by this DocStore")

    def transcript_append(
        mut self, req: AppendReq, timeout_ms: Int
    ) raises -> AppendResult:
        raise Error("denied: transcript_append not supported by this DocStore")

    def transcript_read_range(
        mut self, req: RangeReq, timeout_ms: Int
    ) raises -> TranscriptPage:
        raise Error(
            "denied: transcript_read_range not supported by this DocStore"
        )

    def transcript_chain_head(
        mut self, req: ChainHeadReq, timeout_ms: Int
    ) raises -> String:
        raise Error(
            "denied: transcript_chain_head not supported by this DocStore"
        )

    def transcript_blob_get(
        mut self, req: BlobGetReq, timeout_ms: Int
    ) raises -> String:
        raise Error(
            "denied: transcript_blob_get not supported by this DocStore"
        )

    def transcript_resync_probe(
        mut self, req: ResyncReq, timeout_ms: Int
    ) raises -> ResyncResult:
        raise Error(
            "denied: transcript_resync_probe not supported by this DocStore"
        )
