"""Struct-level CRUD over a `DocStore`.

`put_struct`, `get_struct` and `delete_struct` build one document
transaction from a `Persistable` value, so callers work with their structs
instead of `TxnOp`/`TxnReq`. The struct API speaks `Row`; the XML rendering
of a row is an internal detail of `struct_body.mojo`, so consumers never
import `mxtree`.

`namespace` selects the bound dbschema. It defaults to the struct's document
name, which keeps single-document callers unchanged; pass the shared schema
name when several document types (for example a parent and a child) live in
one namespace.
"""
from std.collections import List

from mxtree import XMLform

from .doc_store import DOC_DEL, DOC_PUT, DocStore, GetReq, TxnOp, TxnReq
from .struct_body import row_to_xml, xml_to_row
from .struct_schema import KeyLike, Persistable, _to_text


def _namespace[T: Persistable](schema: String) -> String:
    if schema.byte_length() > 0:
        return schema.copy()
    return T.doc_name.copy()


def struct_key[T: Persistable](value: T) -> String:
    """The key text of slice-1 structs: field 0 is the `Key[T]`."""
    comptime types = reflect[T].field_types()
    comptime assert conforms_to(
        types[0], KeyLike
    ), "the first field must be Key[T]"
    comptime assert conforms_to(types[0], Writable), "key type must be Writable"
    return _to_text(reflect[T].field_ref[0](value))


def put_struct[
    D: DocStore & Movable & Deinitable, T: Persistable & Movable & Deinitable
](
    mut store: D,
    var value: T,
    expect_rev: Int = 0,
    blind: Bool = False,
    idem_key: String = "",
    namespace: String = "",
    timeout_ms: Int = 5000,
) raises -> Int:
    """Insert (`expect_rev=0`), CAS update (`expect_rev>0`) or blind upsert."""
    var ops = List[TxnOp]()
    ops.append(
        TxnOp(
            DOC_PUT,
            T.doc_name,
            struct_key(value),
            expect_rev,
            blind,
            Optional[XMLform](XMLform.parse(row_to_xml[T](value.to_row()))),
        )
    )
    var result = store.txn(
        TxnReq(_namespace[T](namespace), ops^, idem_key, String()), timeout_ms
    )
    return result.revs[0]


def get_struct[
    D: DocStore & Movable & Deinitable, T: Persistable & Movable & Deinitable
](
    mut store: D,
    key: String,
    namespace: String = "",
    timeout_ms: Int = 5000,
) raises -> Optional[T]:
    var read = store.get(
        GetReq(_namespace[T](namespace), T.doc_name, key), timeout_ms
    )
    if not read.found:
        return Optional[T]()
    return Optional[T](T.from_row(xml_to_row[T](read.body.value())))


def delete_struct[
    D: DocStore & Movable & Deinitable, T: Persistable & Movable & Deinitable
](
    mut store: D,
    key: String,
    expect_rev: Int = 0,
    namespace: String = "",
    timeout_ms: Int = 5000,
) raises -> Int:
    var ops = List[TxnOp]()
    ops.append(
        TxnOp(DOC_DEL, T.doc_name, key, expect_rev, False, Optional[XMLform]())
    )
    var result = store.txn(
        TxnReq(_namespace[T](namespace), ops^, String(), String()), timeout_ms
    )
    return result.revs[0]
