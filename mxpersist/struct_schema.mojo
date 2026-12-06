"""Struct-to-schema mapping: opt-in Mojo structs as document definitions.

A struct conforms to `Persistable`, declares its document name, and marks its
key field with `Key[T]`. The provided `doc_def()` reflects `Self` at compile
time and returns the same `DocDef` the XML schema would describe, so
`generate_ddl` consumes both sources unchanged. `to_body()` is also provided;
`from_body()` must be implemented by the struct because Mojo 1.2.0 cannot
assign a converted value into a field of parameterized type.

Slice 1 supports scalar fields only: `String` (text), `Int` (int) and `Bool`
(bool), plus a `Key[String]` or `Key[Int]` key. The key must be the first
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

from mxtree import XMLform

from .schema import DocDef, ListDef, Member


trait KeyLike:
    """Marker for the field that is the document key."""

    comptime field_type: AnyType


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


def _escape(text: String) -> String:
    var out = String()
    for b in text.as_bytes():
        if b == 38:  # &
            out += "&amp;"
        elif b == 60:  # <
            out += "&lt;"
        elif b == 62:  # >
            out += "&gt;"
        else:
            out += chr(Int(b))
    return out^


trait Persistable:
    """Opt-in document mapping for a Mojo struct.

    Consumers implement `doc_name` and `from_body` and conform; `doc_def()`
    and `to_body()` are provided and reflect `Self`. The checks run at compile
    time whenever `doc_def()` is instantiated.
    """

    comptime doc_name: String

    @staticmethod
    def doc_def() -> DocDef:
        return _doc_def_of[Self]()

    @staticmethod
    def from_body(root: XMLform) raises -> Self:
        ...

    def to_body(self) -> String:
        var out = String("<") + Self.doc_name + ">"
        comptime names = reflect[Self].field_names()
        comptime types = reflect[Self].field_types()
        comptime n = reflect[Self].field_count()
        comptime for i in range(n):
            comptime nm = names[i]
            out += "<" + String(nm) + ">"
            comptime if conforms_to(types[i], Writable):
                comptime if types[i] == Bool:
                    var flag = _to_text(reflect[Self].field_ref[i](self))
                    if flag == "True":
                        out += "true"
                    else:
                        out += "false"
                else:
                    out += _escape(_to_text(reflect[Self].field_ref[i](self)))
            else:
                comptime tn = reflect[types[i]].name()
                comptime assert False, "field type is not Writable: " + tn
            out += "</" + String(nm) + ">"
        out += "</" + Self.doc_name + ">"
        return out^
