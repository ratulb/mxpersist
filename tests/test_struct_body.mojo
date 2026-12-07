from std.testing import assert_equal, assert_true

from mxtree import XMLform

from mxpersist.struct_body import row_to_xml, xml_to_row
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


def _rejects(body: String) -> Bool:
    try:
        _ = xml_to_row[Customer](XMLform.parse(body))
    except:
        return True
    return False


def main() raises:
    var c = Customer(Key[String]("a&b"), "x < y & z", -7, False)
    var text = row_to_xml[Customer](c.to_row())
    assert_equal(
        text,
        (
            "<customer><id>a&amp;b</id><name>x &lt; y &amp; z</name>"
            "<age>-7</age><active>false</active></customer>"
        ),
    )
    var back = Customer.from_row(xml_to_row[Customer](XMLform.parse(text)))
    assert_equal(back.id.value, "a&b")
    assert_equal(back.name, "x < y & z")
    assert_equal(back.age, -7)
    assert_true(not back.active)
    print("  ok   row and XML body round-trip with escaping")

    var o = Order(Key[String]("o1"), Link[Customer]("c1"), 10)
    var otext = row_to_xml[Order](o.to_row())
    assert_equal(
        otext,
        "<order><id>o1</id><customer>c1</customer><total>10</total></order>",
    )
    var oback = Order.from_row(xml_to_row[Order](XMLform.parse(otext)))
    assert_equal(oback.customer.key, "c1")
    assert_equal(oback.total, 10)
    print("  ok   ref fields round-trip as link elements")

    assert_true(
        _rejects("<customer><id>k</id><name>n</name><age>1</age></customer>")
    )
    assert_true(
        _rejects(
            "<customer><id>k</id><name>n</name><age>1</age>"
            "<active>true</active><extra>x</extra></customer>"
        )
    )
    assert_true(
        _rejects(
            "<customer><id>k</id><id>j</id><name>n</name><age>1</age>"
            "<active>true</active></customer>"
        )
    )
    print("  ok   malformed bodies fail closed")
    print("struct body tests passed")
