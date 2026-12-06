from std.collections import Dict, List

comptime DB_IDLE: UInt8 = 73
comptime DB_TXN: UInt8 = 84
comptime DB_FAILED: UInt8 = 69

comptime DB_SUB_CONFLICT = "conflict"
comptime DB_SUB_MISSING = "missing"
comptime DB_SUB_INTEGRITY = "integrity"
comptime DB_SUB_TRANSIENT = "transient"
comptime DB_SUB_INDETERMINATE = "indeterminate"
comptime DB_SUB_DENIED = "denied"
comptime DB_SUB_TYPE = "type"


@fieldwise_init
struct DbValue(Copyable, Movable):
    var is_null: Bool
    var text: String


struct DbError(Copyable, Movable):
    """Structured database failure carried alongside a `DbResult`.

    `code` is the catchable fault code (`native`, `type`, `denied`, ...);
    `subcode` refines `native` using the DB_SUB_* constants. `sqlstate` and
    `constraint` are for mapping only and are not shown to workflow authors.
    """

    var code: String
    var subcode: String
    var sqlstate: String
    var detail: String
    var constraint: String

    def __init__(out self):
        self.code = String()
        self.subcode = String()
        self.sqlstate = String()
        self.detail = String()
        self.constraint = String()

    def __init__(
        out self,
        code: String,
        subcode: String,
        sqlstate: String,
        detail: String,
        constraint: String,
    ):
        self.code = code.copy()
        self.subcode = subcode.copy()
        self.sqlstate = sqlstate.copy()
        self.detail = detail.copy()
        self.constraint = constraint.copy()


struct DbResult(Movable):
    var fields: List[String]
    var rows: List[List[DbValue]]
    var status: UInt8
    var error: Optional[DbError]

    def __init__(out self):
        self.fields = List[String]()
        self.rows = List[List[DbValue]]()
        self.status = DB_IDLE
        self.error = Optional[DbError]()


trait DBStore:
    def query(
        mut self, sql: String, params: List[DbValue], timeout_ms: Int
    ) raises -> DbResult:
        ...
