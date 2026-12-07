from std.testing import assert_equal, assert_true

from mxpersist.schema import DocDef
from mxpersist.struct_schema import Key, Persistable, Link, Row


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


@fieldwise_init
struct Tag(Persistable):
    comptime doc_name = String("tag")
    var id: Key[Int]
    var label: String

    @staticmethod
    def from_row(row: Row) raises -> Self:
        return Self(Key[Int](row.int("id")), row.text("label"))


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

    var row = c.to_row()
    assert_equal(row.text("id"), "c1")
    assert_equal(row.text("name"), "Ann")
    assert_equal(row.int("age"), 30)
    assert_true(row.bool("active"))
    assert_true(row.has("active"))
    assert_true(not row.has("missing"))
    var back = Customer.from_row(row)
    assert_equal(back.id.value, "c1")
    assert_equal(back.name, "Ann")
    assert_equal(back.age, 30)
    assert_true(back.active)
    print("  ok   row round-trips without a document encoding")

    var o = Order(Key[String]("o1"), Link[Customer]("c1"), 10)
    var od = Order.doc_def()
    assert_equal(od.members[1].name, "customer")
    assert_true(od.members[1].is_link())
    assert_equal(od.members[1].to, "customer")
    assert_true(od.members[1].required)
    var o_row = o.to_row()
    assert_equal(o_row.text("customer"), "c1")
    assert_equal(o_row.int("total"), 10)
    var o_back = Order.from_row(o_row)
    assert_equal(o_back.customer.key, "c1")
    assert_equal(o_back.total, 10)
    print("  ok   ref fields map to links and rows")

    var tag_row = Tag(Key[Int](-3), "t").to_row()
    assert_equal(tag_row.int("id"), -3)
    assert_equal(Tag.from_row(tag_row).id.value, -3)
    print("  ok   int key and negative int map to a row")

    var missing = False
    try:
        _ = row.text("missing")
    except:
        missing = True
    assert_true(missing)
    var bad_int = False
    try:
        _ = row.int("name")
    except:
        bad_int = True
    assert_true(bad_int)
    print("  ok   row getters fail closed")
    print("struct schema tests passed")
