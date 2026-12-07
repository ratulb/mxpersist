"""Internal XML adapter for `Persistable` rows.

`Row` is the consumer-facing struct payload. The XML `DocStore` stores a
document body as canonical XML, so this module translates a `Row` to and from
an `XMLform`. It is the only struct module that imports `mxtree`; nothing here
is part of the struct consumer API.
"""
from std.collections import List

from mxtree import XMLform

from .struct_schema import Persistable, Row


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


def row_to_xml[T: Persistable](row: Row) raises -> String:
    """Render a row as the canonical struct body the XML store expects."""
    var out = String("<") + T.doc_name + ">"
    for f in row.fields:
        if f.is_null:
            raise Error("struct body: field '" + f.name + "' is null")
        out += "<" + f.name + ">" + _escape(f.text) + "</" + f.name + ">"
    out += "</" + T.doc_name + ">"
    return out^


def xml_to_row[T: Persistable](body: XMLform) raises -> Row:
    """Parse a struct body, fail-closed on unknown, duplicate or missing fields."""
    var row = Row()
    comptime names = reflect[T].field_names()
    comptime n = reflect[T].field_count()
    var field_names = List[String](capacity=n)
    comptime for i in range(n):
        comptime nm = names[i]
        field_names.append(String(nm))
    var seen = List[Bool](capacity=n)
    for _ in range(n):
        seen.append(False)
    for child in body.children():
        var tag = String(child.tag())
        var index = -1
        for i in range(n):
            if tag == field_names[i]:
                index = i
        if index < 0:
            raise Error("struct body: unknown field '" + tag + "'")
        if seen[index]:
            raise Error("struct body: duplicate field '" + tag + "'")
        seen[index] = True
        row.add(tag, child.text())
    for i in range(n):
        if not seen[i]:
            raise Error("struct body: missing field '" + field_names[i] + "'")
    return row^
