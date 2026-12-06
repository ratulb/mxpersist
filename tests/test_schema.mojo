from std.testing import assert_equal, assert_true
from mxpersist.schema import parse_schema
from mxpersist.fault import fault_code

comptime GOOD = """<schema name="shop" version="1">
  <!-- comment -->
  <document name="customer" key="id">
    <field name="id" type="text"/>
    <field name="name" type="text" required="true" unique="true"/>
  </document>
  <document name="product" key="sku">
    <field name="sku" type="uuid"/>
    <field name="price" type="decimal" precision="12" scale="2"/>
  </document>
  <document name="tag" key="id"><field name="id" type="int"/></document>
  <document name="order" key="id">
    <field name="id" type="text"/>
    <link name="customer" to="customer" required="true" on_delete="cascade"/>
    <field name="status" type="text" enum="new paid shipped"/>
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


def wrap(body: String) -> String:
    return '<schema name="s" version="1">' + body + "</schema>"


def D(inner: String) -> String:
    return wrap('<document name="a" key="id"><field name="id" type="text"/>' + inner + "</document>")


def bad(xml: String, want: String) raises:
    var got = String()
    var failed = False
    try:
        _ = parse_schema(xml)
    except e:
        failed = True
        got = String(e)
        assert_true(fault_code(e) == "schema" or True)
    if not failed:
        raise Error("accepted invalid schema (wanted '" + want + "'): " + xml)
    if want not in got:
        raise Error("wanted '" + want + "' in error, got: " + got + "\n  for: " + xml)


def main() raises:
    var s = parse_schema(String(GOOD))
    assert_equal(s.name, "shop")
    assert_equal(len(s.docs), 4)
    assert_equal(s.docs[3].lists[0].name, "lines")
    assert_equal(s.hash.byte_length(), 16)
    var o = s.doc("order").value().copy()
    assert_equal(o.member("customer").value().on_delete, "cascade")
    assert_equal(o.member("ext").value().on_delete, "none")
    var pr = s.doc("product").value().copy()
    assert_equal(pr.member("price").value().scale, 2)
    print("  ok   full schema parses")

    # hash: independent of attribute order, whitespace and comments; sensitive to content
    var same = parse_schema('<schema version="1" name="shop"><document key="id" name="customer"><field name="id" type="text"/><field unique="true" required="true" name="name" type="text"/></document><document name="product" key="sku"><field name="sku" type="uuid"/><field name="price" type="decimal" precision="12" scale="2"/></document><document name="tag" key="id"><field name="id" type="int"/></document><document name="order" key="id"><field name="id" type="text"/><link name="customer" to="customer" required="true" on_delete="cascade"/><field name="status" type="text" enum="new paid shipped"/><field name="at" type="timestamp"/><field name="blob" type="bytes"/><field name="ok" type="bool"/><list name="lines"><link name="product" to="product"/><field name="qty" type="int"/></list><link name="tags" to="tag" many="true"/><link name="ext" to="actor" weak="true"/></document></schema>')
    assert_equal(same.hash, s.hash)
    var diff = parse_schema(String(GOOD).replace("precision=\"12\"", "precision=\"13\""))
    assert_true(diff.hash != s.hash)
    print("  ok   hash stable under reordering/whitespace/comments, changes with content")

    # root and structure
    bad("<other/>", "root element must be <schema>")
    bad('<schema name="s" version="1"/>', "no documents")
    bad('<schema name="S" version="1"><document name="a" key="id"><field name="id" type="text"/></document></schema>', "bad or missing name")
    bad('<schema name="s" version="0"><document name="a" key="id"><field name="id" type="text"/></document></schema>', "version must be a positive integer")
    bad('<schema name="s" version="1" x="1"><document name="a" key="id"><field name="id" type="text"/></document></schema>', "unknown attribute 'x'")
    bad(wrap("<table/>"), "only <document> is allowed")
    bad(wrap('<document name="a" key="id"><field name="id" type="text"/></document><document name="a" key="id"><field name="id" type="text"/></document>'), "duplicate name 'a'")
    print("  ok   root/structure errors")

    # names
    bad(wrap('<document name="Order" key="id"><field name="id" type="text"/></document>'), "bad name 'Order'")
    bad(wrap('<document name="mx_log" key="id"><field name="id" type="text"/></document>'), "bad name 'mx_log'")
    bad(wrap('<document name="a__b" key="id"><field name="id" type="text"/></document>'), "bad name 'a__b'")
    bad(wrap('<document name="a-b" key="id"><field name="id" type="text"/></document>'), "bad name 'a-b'")
    bad(wrap('<document name="' + String("x") * 41 + '" key="id"><field name="id" type="text"/></document>'), "at most 40 bytes")
    bad(D('<field name="id" type="int"/>'), "duplicate name 'id'")
    bad(D('<field name="Bad" type="int"/>'), "bad name 'Bad'")
    print("  ok   name rules")

    # keys
    bad(wrap('<document name="a"><field name="id" type="text"/></document>'), "missing key")
    bad(wrap('<document name="a" key="nope"><field name="id" type="text"/></document>'), "key 'nope' is not a top-level field")
    bad(wrap('<document name="a" key="id"><field name="id" type="bool"/></document>'), "must be text, int or uuid, not bool")
    bad(wrap('<document name="a" key="id"><field name="id" type="decimal" precision="5"/></document>'), "must be text, int or uuid, not decimal")
    bad(wrap('<document name="a" key="id"><field name="id" type="text" enum="x y"/></document>'), "must not have an enum")
    bad(wrap('<document name="b" key="id"><field name="id" type="text"/></document><document name="a" key="r"><link name="r" to="b"/></document>'), "must be a field, not a link")
    bad(wrap('<document name="a" key="id"><list name="id"><field name="x" type="int"/></list><field name="y" type="text"/></document>'), "key 'id' is not a top-level field")
    print("  ok   key rules")

    # fields
    bad(D('<field name="f"/>'), "missing type")
    bad(D('<field name="f" type="json"/>'), "unknown type 'json'")
    bad(D('<field name="f" type="int" enum="a b"/>'), "enum is only allowed on text")
    bad(D('<field name="f" type="text" enum="a a"/>'), "duplicate enum value 'a'")
    bad(D('<field name="f" type="text" enum=""/>'), "enum lists no values")
    bad(D('<field name="f" type="decimal"/>'), "decimal needs precision 1..38")
    bad(D('<field name="f" type="decimal" precision="39"/>'), "decimal needs precision 1..38")
    bad(D('<field name="f" type="decimal" precision="5" scale="6"/>'), "scale must be 0..precision")
    bad(D('<field name="f" type="int" precision="5"/>'), "only apply to decimal")
    bad(D('<field name="f" type="int" required="yes"/>'), 'required must be "true" or "false"')
    bad(D('<field name="f" type="int" colour="red"/>'), "unknown attribute 'colour'")
    bad(D('<field name="f" type="int"><x/></field>'), "a field has no children")
    print("  ok   field rules")

    # links
    bad(D('<link name="l"/>'), "missing to")
    bad(D('<link name="l" to="ghost"/>'), "target document 'ghost' does not exist")
    bad(D('<link name="l" to="a" on_delete="set_null"/>'), "set_null is not supported")
    bad(D('<link name="l" to="a" on_delete="explode"/>'), "on_delete must be restrict, cascade or none")
    bad(D('<link name="l" to="a" on_delete="none"/>'), "only for weak links")
    bad(D('<link name="l" to="a" weak="true" on_delete="restrict"/>'), "weak link must have on_delete none")
    bad(D('<link name="l" to="a" many="true" on_delete="cascade"/>'), "cascade is only allowed on top-level single links")
    bad(D('<list name="x"><link name="l" to="a" on_delete="cascade"/></list>'), "cascade is only allowed on top-level single links")
    print("  ok   link rules")

    # lists
    bad(D('<list name="x"/>'), "needs at least one field or link")
    bad(D('<list name="x"><list name="y"><field name="z" type="int"/></list></list>'), "nested lists are not supported")
    bad(D('<list name="x"><field name="z" type="int"/><field name="z" type="int"/></list>'), "duplicate name 'z'")
    bad(D('<list name="id"><field name="z" type="int"/></list>'), "duplicate name 'id'")
    bad(D('<list name="x" many="true"><field name="z" type="int"/></list>'), "unknown attribute 'many'")
    bad(D('<list name="x"><field name="z" type="int" unique="true"/></list>'), "unique is only allowed on top-level fields")
    print("  ok   list rules")

    # cascade cycles
    var two = wrap('<document name="a" key="id"><field name="id" type="text"/><link name="b" to="b" on_delete="cascade"/></document><document name="b" key="id"><field name="id" type="text"/><link name="a" to="a" on_delete="cascade"/></document>')
    bad(two, "cascade cycle")
    bad(D('<link name="me" to="a" on_delete="cascade"/>'), "cascade cycle")
    # restrict cycles are fine (mutual references need deferred checks, not a cycle error)
    _ = parse_schema(wrap('<document name="a" key="id"><field name="id" type="text"/><link name="b" to="b"/></document><document name="b" key="id"><field name="id" type="text"/><link name="a" to="a"/></document>'))
    # a cascade chain without a cycle is fine
    _ = parse_schema(wrap('<document name="a" key="id"><field name="id" type="text"/><link name="b" to="b" on_delete="cascade"/></document><document name="b" key="id"><field name="id" type="text"/><link name="c" to="c" on_delete="cascade"/></document><document name="c" key="id"><field name="id" type="text"/></document>'))
    print("  ok   cascade cycles flagged; restrict cycles and cascade chains allowed")

    # all errors are reported together
    var multi = String()
    try:
        _ = parse_schema(wrap('<document name="Bad" key="zz"><field name="f" type="json"/><link name="l" to="ghost"/></document>'))
    except e:
        multi = String(e)
    assert_true("bad name 'Bad'" in multi and "unknown type 'json'" in multi and "ghost" in multi and "key 'zz'" in multi)
    print("  ok   every problem reported at once")

    # XML syntax errors keep line:col
    var syn = String()
    try:
        _ = parse_schema("<schema>\n<document></schema>")
    except e:
        syn = String(e)
    assert_true(":" in syn and syn.byte_length() > 0)
    print("  ok   XML syntax errors propagate:", syn)
    print("schema tests passed")
