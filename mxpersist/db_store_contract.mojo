from .db_store import DBStore, DB_IDLE, DbResult, DbValue


def _text(value: String) -> DbValue:
    return DbValue(False, value)


def _null() -> DbValue:
    return DbValue(True, String())


def _check(cond: Bool, what: String) raises:
    if not cond:
        raise Error("db store contract failure: " + what)


def _case(name: String):
    print("  ok  ", name)


def _expect_fault[S: DBStore](mut s: S, sql: String) raises:
    var failed = False
    try:
        _ = s.query(sql, List[DbValue](), 1000)
    except:
        failed = True
    _check(failed, "expected query to fail: " + sql)


def run_db_contract[S: DBStore](mut s: S) raises:
    var no_params = List[DbValue]()
    var created = s.query("CREATE TEMP TABLE mx_db_contract (k text primary key, v text)", no_params, 1000)
    _check(created.status == DB_IDLE, "ddl status idle")
    _case("ddl")

    var insert = List[DbValue]()
    insert.append(_text(String("alpha")))
    insert.append(_text(String("one")))
    var r1 = s.query("INSERT INTO mx_db_contract(k, v) VALUES ($1, $2)", insert, 1000)
    _check(r1.status == DB_IDLE, "insert status idle")
    var insert_null = List[DbValue]()
    insert_null.append(_text(String("beta")))
    insert_null.append(_null())
    _ = s.query("INSERT INTO mx_db_contract(k, v) VALUES ($1, $2)", insert_null, 1000)
    _case("parameterized insert with null")

    var select = List[DbValue]()
    var rows = s.query("SELECT k, v FROM mx_db_contract ORDER BY k", select, 1000)
    _check(len(rows.fields) == 2, "select field count")
    _check(len(rows.rows) == 2, "select row count")
    _check(rows.rows[0][0].text == String("alpha"), "first key")
    _check(rows.rows[0][1].text == String("one"), "first value")
    _check(rows.rows[1][1].is_null, "second value null")
    _case("select and result mapping")

    var by_key = List[DbValue]()
    by_key.append(_text(String("alpha")))
    var cached1 = s.query("SELECT k, v FROM mx_db_contract WHERE k = $1", by_key, 1000)
    var cached2 = s.query("SELECT k, v FROM mx_db_contract WHERE k = $1", by_key, 1000)
    _check(len(cached1.rows) == 1 and len(cached2.rows) == 1, "repeated cached query")
    _case("repeated query")

    _ = s.query("BEGIN", no_params, 1000)
    var rollback_insert = List[DbValue]()
    rollback_insert.append(_text(String("gamma")))
    rollback_insert.append(_text(String("three")))
    _ = s.query("INSERT INTO mx_db_contract(k, v) VALUES ($1, $2)", rollback_insert, 1000)
    _ = s.query("ROLLBACK", no_params, 1000)
    var after_rollback = s.query("SELECT k, v FROM mx_db_contract ORDER BY k", select, 1000)
    _check(len(after_rollback.rows) == 2, "rollback discards insert")
    _case("transaction rollback")

    _expect_fault(s, String("SELECT * FROM mx_db_contract WHERE"))
    _case("sanitized failure")
