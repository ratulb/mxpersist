"""Struct-to-schema mapping: opt-in Mojo structs as document definitions.

A struct conforms to `Persistable`, declares its document name, and marks its
key field with `Key[T]`. The provided `doc_def()` reflects `Self` at compile
time and returns the same `DocDef` the XML schema would describe, so
`generate_ddl` consumes both sources unchanged.

The struct-facing value carrier is `Row`: named text fields with no document
encoding. The provided `to_row()` reflects `Self`; `from_row()` must be
implemented by the struct because Mojo 1.2.0 cannot assign a converted value
into a field of parameterized type. The XML `DocStore` adapter lives in
`struct_body.mojo`, so struct consumers never import `mxtree`.

Slice 1 supports scalar fields: `String` (text), `Int` (int) and `Bool`
(bool), a `Key[String]` or `Key[Int]` key, and a single strong
`Link[Target]` link to another `Persistable` document. The key must be the first
field in slice 1: Mojo 1.2.0 comptime loops cannot accumulate a count, so
"exactly one key" is enforced as "field 0 is the key and no other field is".
Unsupported shapes fail compilation with a `comptime assert` naming the
field.

Type classification is done inline in one generic function on purpose: in
Mojo 1.2.0, `T == String`-style comparisons only fold when `T` is a direct
parameter or a local of the enclosing generic context, not when a type
expression is passed down into another helper.
"""
from std.collections import List
from std.io import Writer

from .schema import DocDef, ListDef, Member


trait KeyLike:
    """Marker for the field that is the document key."""

    comptime field_type: AnyType


trait LinkLike:
    """Marker for a single strong link to another document."""

    comptime target_doc_name: String


struct Key[T: Movable & Deinitable & Writable](KeyLike, Writable):
    """Wraps the key field: `var id: Key[String]`."""

    comptime field_type = Self.T
    var value: Self.T

    def __init__(out self, var value: Self.T):
        self.value = value^

    def write_to[W: Writer](self, mut writer: W):
        writer.write(self.value)


def _field(name: String, type: String) -> Member:
    return Member(
        0,
        name,
        type,
        True,
        List[String](),
        0,
        0,
        False,
        String(),
        False,
        False,
        String(),
    )


def _link(name: String, target: String) -> Member:
    return Member(
        1,
        name,
        String(),
        True,
        List[String](),
        0,
        0,
        False,
        target,
        False,
        False,
        String(),
    )


def _doc_def_of[T: Persistable]() -> DocDef:
    comptime names = reflect[T].field_names()
    comptime types = reflect[T].field_types()
    comptime n = reflect[T].field_count()
    comptime assert n >= 1, "Persistable needs at least one field"
    comptime doc = T.doc_name
    comptime assert (
        doc.byte_length() > 0
    ), "Persistable.doc_name must not be empty"

    comptime assert conforms_to(
        types[0], KeyLike
    ), "the first field must be Key[T]"
    comptime for j in range(1, n):
        comptime assert not conforms_to(
            types[j], KeyLike
        ), "Persistable needs exactly one Key[T] field"
    comptime key_field = names[0]
    comptime key_type = types[0].field_type
    comptime if key_type != String and key_type != Int:
        comptime ktn = reflect[key_type].name()
        comptime assert False, (
            "unsupported key type '"
            + ktn
            + "' (slice 1: Key[String], Key[Int])"
        )

    var members = List[Member]()
    comptime for i in range(n):
        comptime fname = names[i]
        comptime if conforms_to(types[i], KeyLike):
            comptime if key_type == String:
                members.append(_field(String(fname), String("text")))
            comptime if key_type == Int:
                members.append(_field(String(fname), String("int")))
        else:
            comptime if conforms_to(types[i], LinkLike):
                comptime target = types[i].target_doc_name
                members.append(_link(String(fname), String(target)))
            comptime if not conforms_to(types[i], LinkLike):
                comptime if types[i] == String:
                    members.append(_field(String(fname), String("text")))
                comptime if types[i] == Int:
                    members.append(_field(String(fname), String("int")))
                comptime if types[i] == Bool:
                    members.append(_field(String(fname), String("bool")))
                comptime if types[i] != String and types[i] != Int and types[
                    i
                ] != Bool:
                    comptime tn = reflect[types[i]].name()
                    comptime assert False, (
                        "unsupported field type '"
                        + tn
                        + "' (slice 1: String, Int, Bool)"
                    )
    return DocDef(String(doc), String(key_field), members^, List[ListDef]())


def _to_text[V: Writable](value: V) -> String:
    return String(value)


@fieldwise_init
struct FieldValue(Copyable, Movable):
    """One named field of a `Row`; `is_null` is reserved for nullable fields."""

    var name: String
    var text: String
    var is_null: Bool


struct Row(Movable):
    """Neutral struct payload: named text fields, no document encoding."""

    var fields: List[FieldValue]

    def __init__(out self):
        self.fields = List[FieldValue]()

    def add(mut self, name: String, text: String, is_null: Bool = False):
        self.fields.append(FieldValue(name, text, is_null))

    def has(self, name: String) -> Bool:
        for f in self.fields:
            if f.name == name:
                return True
        return False

    def _get(self, name: String) raises -> FieldValue:
        for f in self.fields:
            if f.name == name:
                if f.is_null:
                    raise Error("struct row: field '" + name + "' is null")
                return f.copy()
        raise Error("struct row: missing field '" + name + "'")

    def text(self, name: String) raises -> String:
        return self._get(name).text

    def int(self, name: String) raises -> Int:
        return Int(self._get(name).text)

    def bool(self, name: String) raises -> Bool:
        var raw = self._get(name).text
        if raw == "true":
            return True
        if raw == "false":
            return False
        raise Error("struct row: field '" + name + "' is not a bool")


trait Persistable:
    """Opt-in document mapping for a Mojo struct.

    Consumers implement `doc_name` and `from_row` and conform; `doc_def()` and
    `to_row()` are provided and reflect `Self`. The checks run at compile time
    whenever `doc_def()` is instantiated.
    """

    comptime doc_name: String

    @staticmethod
    def doc_def() -> DocDef:
        return _doc_def_of[Self]()

    @staticmethod
    def from_row(row: Row) raises -> Self:
        ...

    def to_row(self) -> Row:
        var row = Row()
        comptime names = reflect[Self].field_names()
        comptime types = reflect[Self].field_types()
        comptime n = reflect[Self].field_count()
        comptime for i in range(n):
            comptime nm = names[i]
            comptime if conforms_to(types[i], Writable):
                comptime if types[i] == Bool:
                    var flag = _to_text(reflect[Self].field_ref[i](self))
                    var text = String("false")
                    if flag == "True":
                        text = "true"
                    row.add(String(nm), text)
                else:
                    row.add(
                        String(nm), _to_text(reflect[Self].field_ref[i](self))
                    )
            else:
                comptime tn = reflect[types[i]].name()
                comptime assert False, "field type is not Writable: " + tn
        return row^


struct Link[T: Persistable](LinkLike, Writable):
    """Single strong link to another document: `var parent: Link[Customer]`."""

    comptime target_doc_name = Self.T.doc_name
    var key: String

    def __init__(out self, key: String):
        self.key = key.copy()

    def write_to[W: Writer](self, mut writer: W):
        writer.write(self.key)
