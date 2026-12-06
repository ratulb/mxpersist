from std.testing import assert_equal, assert_true

from mxpersist.schema import DocDef
from mxpersist.struct_schema import Key, Persistable


@fieldwise_init
struct Customer(Persistable):
    comptime doc_name = String("customer")
    var id: Key[String]
    var name: String
    var age: Int
    var active: Bool


@fieldwise_init
struct Tag(Persistable):
    comptime doc_name = String("tag")
    var id: Key[Int]
    var label: String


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
    print("struct schema tests passed")
