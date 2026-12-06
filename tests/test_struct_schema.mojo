from std.testing import assert_equal, assert_true

from mxtree import XMLform

from mxpersist.schema import DocDef
from mxpersist.struct_schema import Key, Persistable


@fieldwise_init
struct Customer(Persistable):
    comptime doc_name = String("customer")
    var id: Key[String]
    var name: String
    var age: Int
    var active: Bool

    @staticmethod
    def from_body(root: XMLform) raises -> Self:
        var id = String()
        var name = String()
        var age = 0
        var active = False
        for c in root.children():
            var tag = String(c.tag())
            if tag == "id":
                id = c.text()
            elif tag == "name":
                name = c.text()
            elif tag == "age":
                age = Int(c.text())
            elif tag == "active":
                active = c.text() == "true"
        return Self(Key[String](id), name, age, active)


@fieldwise_init
struct Tag(Persistable):
    comptime doc_name = String("tag")
    var id: Key[Int]
    var label: String

    @staticmethod
    def from_body(root: XMLform) raises -> Self:
        var id = 0
        var label = String()
        for c in root.children():
            var tag = String(c.tag())
            if tag == "id":
                id = Int(c.text())
            elif tag == "label":
                label = c.text()
        return Self(Key[Int](id), label)


def main() raises:
    var c = Customer(Key[String]("c1"), "Ann", 30, True)
    assert_equal(c.id.value, "c1")
    assert_equal(c.age, 30)
    var d = Customer.doc_def()
    assert_equal(d.name, "customer")
    assert_equal(d.key, "id")
    assert_equal(len(d.members), 4)
    assert_equal(d.members[0].name, "id")
    assert_equal(d.members[0].type, "text")
    assert_equal(d.members[1].name, "name")
    assert_equal(d.members[1].type, "text")
    assert_equal(d.members[2].name, "age")
    assert_equal(d.members[2].type, "int")
    assert_equal(d.members[3].name, "active")
    assert_equal(d.members[3].type, "bool")
    for m in d.members:
        assert_true(m.required)
        assert_true(m.is_field())
    assert_equal(len(d.lists), 0)
    print("  ok   text-keyed struct maps to a DocDef")

    var t = Tag(Key[Int](7), "blue")
    assert_equal(t.id.value, 7)
    var td = Tag.doc_def()
    assert_equal(td.name, "tag")
    assert_equal(td.key, "id")
    assert_equal(td.members[0].type, "int")
    assert_equal(td.members[1].type, "text")
    print("  ok   int-keyed struct maps to a DocDef")

    var body = c.to_body()
    assert_equal(
        body,
        "<customer><id>c1</id><name>Ann</name><age>30</age><active>true</active></customer>",
    )
    var parsed = XMLform.parse(body)
    var back = Customer.from_body(parsed)
    assert_equal(back.id.value, "c1")
    assert_equal(back.name, "Ann")
    assert_equal(back.age, 30)
    assert_true(back.active)
    print("  ok   body round-trips through XML")

    var tricky = Customer(Key[String]("a&b"), "x < y & z", -7, False)
    var tricky_body = tricky.to_body()
    assert_equal(
        tricky_body,
        (
            "<customer><id>a&amp;b</id><name>x &lt; y &amp;"
            " z</name><age>-7</age><active>false</active></customer>"
        ),
    )
    var tricky_back = Customer.from_body(XMLform.parse(tricky_body))
    assert_equal(tricky_back.id.value, "a&b")
    assert_equal(tricky_back.name, "x < y & z")
    assert_equal(tricky_back.age, -7)
    assert_true(not tricky_back.active)
    print("  ok   text is escaped and unescaped")

    var tag_body = Tag(Key[Int](-3), "t").to_body()
    assert_equal(tag_body, "<tag><id>-3</id><label>t</label></tag>")
    print("  ok   int key and negative int serialize")
    print("struct schema tests passed")
