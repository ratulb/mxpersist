from std.testing import assert_equal, assert_true
from mxpersist.schema import parse_schema, Schema
from mxpersist.instance import (
    validate_instance, valid_int, valid_uuid, valid_decimal, valid_base64, valid_timestamp,
)
from mxtree import parse_canonical
from mxpersist.fault import fault_code

comptime SCHEMA = """<schema name="shop" version="1">
  <document name="customer" key="id">
    <field name="id" type="text"/>
    <field name="name" type="text" required="true"/>
    <field name="email" type="text" unique="true"/>
  </document>
  <document name="product" key="sku"><field name="sku" type="uuid"/></document>
  <document name="tag" key="id"><field name="id" type="int"/></document>
  <document name="order" key="id">
    <field name="id" type="text"/>
    <link name="customer" to="customer" required="true"/>
    <field name="status" type="text" enum="new paid shipped"/>
    <field name="total" type="decimal" precision="12" scale="2"/>
    <field name="at" type="timestamp"/>
    <field name="blob" type="bytes"/>
    <field name="ok" type="bool"/>
    <list name="lines">
      <link name="product" to="product"/>
      <field name="qty" type="int"/>
    </list>
    <link name="tags" to="tag" many="true"/>
    <link name="ext" to="actor" weak="true"/>
  </document>
</schema>"""

comptime U1 = "123e4567-e89b-12d3-a456-426614174000"
comptime U2 = "00000000-0000-0000-0000-000000000001"

comptime GOOD = '<order><id>o1</id><customer>c1</customer><status>paid</status><total>12.50</total><at>2026-11-29T10:20:30Z</at><blob>aGk=</blob><ok>true</ok><lines><item><product>' + U1 + '</product><qty>2</qty></item><item><qty>-7</qty></item></lines><tags><ref>5</ref><ref>9</ref></tags><ext>actor/a1</ext></order>'


def ok(s: Schema, coll: String, xml: String) raises:
    try:
        _ = validate_instance(s, coll, parse_canonical(xml))
    except e:
        raise Error("expected valid, got: " + String(e) + "\n  for " + xml)


def bad(s: Schema, coll: String, xml: String, want: String) raises:
    var got = String()
    var failed = False
    try:
        _ = validate_instance(s, coll, parse_canonical(xml))
    except e:
        failed = True
        got = String(e)
        assert_equal(fault_code(e), "invalid")
    if not failed:
        raise Error("accepted invalid instance (wanted '" + want + "'): " + xml)
    if want not in got:
        raise Error("wanted '" + want + "' in: " + got + "\n  for " + xml)


def with_(field_xml: String) -> String:
    return '<order><id>o1</id><customer>c1</customer>' + field_xml + '</order>'


def main() raises:
    var s = parse_schema(String(SCHEMA))

    # scalar validators
    for v in ["0", "7", "-7", "9223372036854775807", "-9223372036854775808"]:
        assert_true(valid_int(String(v)), "int " + String(v))
    for v in ["", "-", "-0", "01", "+1", "1.0", " 1", "9223372036854775808", "-9223372036854775809", "12345678901234567890", "1e3"]:
        assert_true(not valid_int(String(v)), "not int '" + String(v) + "'")
    assert_true(valid_uuid(String(U1)) and not valid_uuid("123E4567-E89B-12D3-A456-426614174000") and not valid_uuid("123e4567e89b12d3a456426614174000"))
    for v in ["12.50", "0.00", "-1.25", "9999999999.99", "100.00"]:
        assert_true(valid_decimal(String(v), 12, 2), "dec " + String(v))
    for v in ["12.5", "12", "-0.00", "01.00", "12.500", "10000000000.00", ".50", "1.2.3", "", "-", "1,00"]:
        assert_true(not valid_decimal(String(v), 12, 2), "not dec '" + String(v) + "'")
    assert_true(valid_decimal("5", 3, 0) and not valid_decimal("5.", 3, 0) and not valid_decimal("5.0", 3, 0) and not valid_decimal("1000", 3, 0))
    for v in ["", "aGk=", "aGVsbG8=", "aGVsbA==", "AAAA"]:
        assert_true(valid_base64(String(v)), "b64 '" + String(v) + "'")
    for v in ["a", "aGk", "aG k=", "aGk=\n", "====", "a-k="]:
        assert_true(not valid_base64(String(v)), "not b64 '" + String(v) + "'")
    for v in ["2026-11-29T10:20:30Z", "2024-02-29T00:00:00Z", "2026-11-29T23:59:59.123456Z", "2000-02-29T12:00:00Z"]:
        assert_true(valid_timestamp(String(v)), "ts " + String(v))
    for v in ["2026-11-29 10:20:30Z", "2026-11-29T10:20:30", "2026-11-29T10:20:30+00:00", "2023-02-29T00:00:00Z", "1900-02-29T00:00:00Z", "2026-13-01T00:00:00Z", "2026-11-31T00:00:00Z", "2026-11-29T24:00:00Z", "2026-11-29T10:60:00Z", "2026-11-29T10:20:30.5Z", "2026-11-29T10:20:30.1234567Z", "2026-11-29T10:20:60Z"]:
        assert_true(not valid_timestamp(String(v)), "not ts " + String(v))
    print("  ok   canonical scalar validators")

    # a valid instance, with extraction
    var v = validate_instance(s, "order", parse_canonical(GOOD))
    assert_equal(v.key, "o1")
    assert_equal(len(v.refs), 5)
    var paths = List[String]()
    for r in v.refs:
        paths.append(r.path)
    assert_equal(paths[0], "customer")
    var joined = String()
    for p in paths:
        joined += p + ";"
    assert_equal(joined, "customer;tags[1];tags[2];ext;lines[1]/product;")
    assert_true(v.refs[3].weak and not v.refs[0].weak)
    assert_equal(v.refs[4].coll, "product")
    assert_equal(v.refs[4].key, String(U1))
    assert_equal(v.refs[1].key, "5")
    print("  ok   valid order: key and link refs extracted with paths")

    var cv = validate_instance(s, "customer", parse_canonical("<customer><id>c1</id><name>Ann</name><email>a@x.io</email></customer>"))
    assert_equal(cv.key, "c1")
    assert_equal(len(cv.uniques), 1)
    assert_equal(cv.uniques[0].field, "email")
    assert_equal(cv.uniques[0].value, "a@x.io")
    ok(s, "customer", "<customer><name/><id>c1</id></customer>")  # empty text is a value, order is free
    print("  ok   unique values extracted; member order is free")

    # optional members may be absent
    ok(s, "order", "<order><id>o1</id><customer>c1</customer></order>")
    ok(s, "order", "<order><id>o1</id><customer>c1</customer><lines/><tags/></order>")

    # structure
    bad(s, "order", "<other/>", "root element must be <order>")
    bad(s, "ghost", "<ghost/>", "unknown document type 'ghost'")
    bad(s, "order", "<order><customer>c1</customer></order>", "id: required but missing")
    bad(s, "order", "<order><id>o1</id></order>", "customer: required but missing")
    bad(s, "order", with_("<nope/>"), "nope: unknown element")
    bad(s, "order", with_("<status>paid</status><status>new</status>"), "status: appears more than once")
    bad(s, "order", '<order x="1"><id>o1</id><customer>c1</customer></order>', "order: attributes are not allowed")
    bad(s, "order", with_('<status a="1">paid</status>'), "status: attributes are not allowed")
    bad(s, "order", "<order>stray<id>o1</id><customer>c1</customer></order>", "text is not allowed here")
    bad(s, "order", with_("<status><x/></status>"), "expected a value, found child elements")
    bad(s, "order", with_("<lines><row/></lines>"), "lines[1]: expected <item>, found <row>")
    bad(s, "order", with_("<lines>x</lines>"), "lines: text is not allowed here")
    bad(s, "order", with_("<lines/><lines/>"), "lines: appears more than once")
    bad(s, "order", with_("<tags><item>1</item></tags>"), "tags[1]: expected <ref>")
    bad(s, "order", with_("<tags><ref>1</ref><ref>1</ref></tags>"), "tags[2]: duplicate ref '1'")
    bad(s, "order", with_("<lines><item><qty>1</qty><qty>2</qty></item></lines>"), "lines[1]/qty: appears more than once")
    bad(s, "order", with_("<lines><item><zip>1</zip></item></lines>"), "lines[1]/zip: unknown element")
    print("  ok   structural errors")

    # values, with paths
    bad(s, "order", with_("<status>lost</status>"), "status: not one of the enum values: 'lost'")
    bad(s, "order", with_("<total>12.5</total>"), "total: not a canonical decimal(12,2)")
    bad(s, "order", with_("<at>yesterday</at>"), "at: not a canonical UTC timestamp")
    bad(s, "order", with_("<blob>a b=</blob>"), "blob: not canonical base64")
    bad(s, "order", with_("<ok>yes</ok>"), "ok: not true/false")
    bad(s, "order", with_("<lines><item><qty>1.5</qty></item></lines>"), "lines[1]/qty: not a canonical int: '1.5'")
    bad(s, "order", with_("<lines><item><qty>1</qty></item><item><qty> 2</qty></item></lines>"), "lines[2]/qty: not a canonical int: ' 2'")
    bad(s, "order", with_("<lines><item><product>NOT-A-UUID</product></item></lines>"), "lines[1]/product: not a valid uuid key for 'product'")
    bad(s, "order", with_("<tags><ref>abc</ref></tags>"), "tags[1]: not a valid int key for 'tag'")
    bad(s, "order", '<order><id>o1</id><customer></customer></order>', "customer: not a valid text key for 'customer'")
    bad(s, "order", '<order><id></id><customer>c1</customer></order>', "id: invalid key")
    bad(s, "order", with_("<ext></ext>"), "ext: weak link key must be 1..512 bytes")
    bad(s, "order", with_("<total>1</total>") .replace("1</total>", "1.00</total>").replace("<total>1.00", "<total>1000000000000.00"), "total: not a canonical decimal")
    bad(s, "customer", "<customer><id>c1</id></customer>", "name: required but missing")
    print("  ok   value errors with paths")

    # every problem is reported at once
    var all = String()
    try:
        _ = validate_instance(s, "order", parse_canonical("<order><status>lost</status><total>x</total><zz/></order>"))
    except e:
        all = String(e)
    assert_true("id: required" in all and "customer: required" in all and "status:" in all and "total:" in all and "zz: unknown" in all)
    print("  ok   all problems reported together")

    # generate valid instances, then mutate: every mutant must be rejected
    var seed = UInt64(12345)
    var accepted_mutants = 0
    var mutants = 0
    for round in range(300):
        seed = seed * 6364136223846793005 + 1442695040888963407
        var r = Int((seed >> 33) % 1000)
        var qty = String(r - 500)
        var cents = String(r % 100)
        if len(cents.as_bytes()) == 1:
            var c0 = cents
            cents = "0" + c0
        var total = String(r) + "." + cents
        var base = '<order><id>o' + String(round) + '</id><customer>c' + String(r) + '</customer><status>paid</status><total>' + total + '</total><lines><item><qty>' + qty + '</qty></item></lines><tags><ref>' + String(r) + '</ref></tags></order>'
        ok(s, "order", base)
        var muts = List[String]()
        muts.append(base.replace("<status>paid", "<status>PAID"))
        muts.append(base.replace("<total>" + total, "<total>" + total + "0"))
        muts.append(base.replace("<qty>" + qty, "<qty>0" + qty if r - 500 >= 0 else "<qty>+" + String(r)))
        muts.append(base.replace("</customer>", "</customer><customer>c9</customer>"))
        muts.append(base.replace("<id>o" + String(round) + "</id>", ""))
        muts.append(base.replace("<tags>", "<tags><ref>x</ref>"))
        muts.append(base.replace("<qty>", "<qty a='1'>"))
        muts.append(base.replace("<item>", "<item><extra/>"))
        muts.append(base.replace("<total>", "<totl>").replace("</total>", "</totl>"))
        for m in muts:
            mutants += 1
            try:
                _ = validate_instance(s, "order", parse_canonical(m))
                accepted_mutants += 1
                print("ACCEPTED MUTANT:", m)
            except e:
                pass
    assert_equal(accepted_mutants, 0)
    print("  ok   fuzz:", 300, "valid instances accepted,", mutants, "mutants rejected")
    print("instance tests passed")
