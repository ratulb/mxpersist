# mxpersist

Persistence contracts shared by the mx database providers: document schemas
(XML or Mojo structs), instance validation, migration planning, catalog
metadata, store traits, and faults.

`mxpersist` is the backend-independent persistence layer of the mxcore
family. It owns the contracts and does no I/O: `mxdb-pg` implements them for
PostgreSQL. It is built on [`mxtree`](https://github.com/ratulb/mxtree) for XML
and JSON primitives.

The standing goal of the family is recorded in `mxcore/docs/VISION.md`;
this repo must stay standalone, composable, safe, fault-tolerant and
reproducible.

## Contents

- [Install](#install)
- [Two ways to describe a schema](#two-ways-to-describe-a-schema)
- [Validating a document](#validating-a-document)
- [Store contracts](#store-contracts)
- [Struct CRUD over any store](#struct-crud-over-any-store)
- [Migration and catalog](#migration-and-catalog)
- [Faults](#faults)
- [Module map](#module-map)
- [Testing](#testing)
- [Status and limits](#status-and-limits)
- [Further reading](#further-reading)

## Install

`mxpersist` is consumed as a pinned pixi git dependency (the repositories are
private while they evolve):

```toml
[dependencies]
mojo = "==1.2.0"
mxpersist = { git = "https://github.com/ratulb/mxpersist", rev = "<pinned-rev>" }
```

`mxtree` arrives through the package's run dependencies. Then import the
public surface from the package root:

```mojo
from mxpersist import Schema, parse_schema, validate_instance
```

`generate_ddl` and the PostgreSQL stores live in `mxdb-pg`, not here.

## Two ways to describe a schema

Both sources produce the same `Schema`/`DocDef` metadata, so a DDL generator
(in `mxdb-pg`) consumes either one unchanged.

### XML schema

A schema document declares documents, their key, scalar fields, strong/weak
links, and embedded lists:

```xml
<schema name="shop" version="1">
  <document name="customer" key="id">
    <field name="id" type="text"/>
    <field name="name" type="text" required="true" unique="true"/>
  </document>
  <document name="product" key="sku">
    <field name="sku" type="uuid"/>
  </document>
  <document name="tag" key="id">
    <field name="id" type="int"/>
  </document>
  <document name="order" key="id">
    <field name="id" type="text"/>
    <link name="customer" to="customer" required="true"/>
    <field name="total" type="decimal" precision="12" scale="2"/>
    <list name="lines">
      <link name="product" to="product"/>
      <field name="qty" type="int"/>
    </list>
    <link name="tags" to="tag" many="true"/>
  </document>
</schema>
```

```mojo
from mxpersist import parse_schema

var schema = parse_schema(schema_text)
var found = schema.doc("order")
if found:
    var order = found.value().copy()
```

`parse_schema` parses and validates in one step, raising a `schema` fault that
lists every problem. If you already hold a parsed tree, `validate_schema(root)`
returns the problem list instead (an empty list means valid).

Schema v1 rules:

- field types: `text`, `int`, `bool`, `uuid`, `decimal(precision, scale)`,
  `bytes`, `timestamp`;
- exactly one top-level key field, of type `text`, `int` or `uuid`;
- `on_delete`: `restrict` (default), `cascade` (top-level single links only),
  or `none` for weak links; `set_null` is rejected;
- names are lowercase `[a-z_][a-z0-9_]*`, at most 40 bytes, must not start with
  `mx_`, and may not contain `__` (reserved for generated link tables).

In instances a link is just the target key as text:
`<customer>c-17</customer>`.

### Mojo struct schema

A struct opts in by conforming to `Persistable`, marking its key with
`Key[T]`, and implementing `from_row`:

```mojo
from mxpersist import Key, Link, Persistable, Row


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
```

You write `doc_name` and `from_row`; everything else is reflected:

```mojo
var defn = Customer.doc_def()   # DocDef: name, key, members, lists
var row = Customer(Key[String]("c1"), "Ann", 30, True).to_row()
var back = Customer.from_row(row)
```

Rules are enforced at compile time with a message naming the struct and field:

- the first field is the key and no other field is (`Key[String]` or
  `Key[Int]` today);
- fields are `String`, `Int`, `Bool` (text/int/bool members) or a single strong
  `Link[Target]` to another `Persistable` document;
- anything else fails to compile.

`Row` is a neutral carrier of named text fields - `text(name)`, `int(name)`,
`bool(name)`, `has(name)` - with no document encoding attached. `from_row` is
required from you because Mojo 1.2.0 cannot assign a converted value into a
field of parameterized type.

### Both produce a `DocDef`

`doc_def()` returns `DocDef(name, key, members, lists)`; XML parsing fills the
same structure. That is why DDL generation does not care which source you
used.

## Validating a document

`validate_instance(schema, doc_name, body)` checks one XML document against
the schema and returns the extracted key, link references, and unique values:

```mojo
from mxtree import XMLform
from mxpersist import validate_instance

var body = XMLform.parse(
    "<customer><id>c1</id><name>Ann</name></customer>"
)
var valid = validate_instance(schema, "customer", body)
print(valid.key)          # c1
for r in valid.refs:
    print(r.path, r.coll, r.key, r.weak)
for u in valid.uniques:
    print(u.field, u.value)
```

Validation is strict: unknown elements, duplicates, invalid keys, wrong types,
bad enum values, and malformed timestamps all raise an `invalid` fault listing
every problem with a path.

## Store contracts

Three traits define what a backend provides. `mxdb-pg` implements all three.

| Contract | Purpose | Main types |
|---|---|---|
| `DBStore` | SQL over a connection/transaction | `DbValue`, `DbResult`, `DbError` |
| `DocStore` | typed document operations over one namespace | `GetReq`, `ScanReq`, `RefReq`, `TxnReq`, `TxnOp`, `TxnResult`, `DocRead`, `DocRow`, `ScanPage` |
| `LeaseStore` | renewable per-instance leases with epoch fencing | `LeaseRow` |

`DBStore` is one method:

```mojo
def query(
    mut self, sql: String, params: List[DbValue], timeout_ms: Int
) raises -> DbResult
```

`DbResult` carries `fields`, `rows`, the `ReadyForQuery`-style `status`
(`DB_IDLE`, `DB_TXN`, `DB_FAILED`) and an optional structured `DbError`
(`code`, `subcode`, `sqlstate`, `detail`, `constraint`). `native` subcodes are
`conflict`, `missing`, `integrity`, `transient`, `indeterminate`, `denied`,
`type`.

`DocStore` exposes `get`, `scan`, `referrers`, and `txn` (multi-op transaction
with per-op CAS via `expect_rev` and optional idempotency via `idem_key`).
Bodies are `mxtree.XMLform` at this XML-facing contract level.

To bring up a new backend, implement `DBStore` and run the shared conformance
suite:

```mojo
from mxpersist.db_store_contract import run_db_contract

run_db_contract(my_store)
```

It exercises DDL, parameterized inserts with NULL, result mapping, repeated
queries, transaction rollback, and sanitized failures.

## Struct CRUD over any store

`struct_store` builds one document transaction from a `Persistable` value, so
callers never touch `TxnOp`:

```mojo
from mxpersist import delete_struct, get_struct, put_struct

var rev = put_struct(store, Customer(Key[String]("c1"), "Ann", 30, True))
var rev2 = put_struct(
    store, Customer(Key[String]("c1"), "Ann B", 31, False), expect_rev=rev
)
var read = get_struct[Store, Customer](store, "c1")
if read:
    var got = read.take()
_ = delete_struct[Store, Customer](store, "c1", expect_rev=rev2)
```

Pass `namespace="shop"` when several document types share one dbschema (for
example a parent and a child linked by `Link`). The namespace defaults to the
struct's document name for single-document callers.

Struct helpers speak `Row`. The XML rendering used by the XML `DocStore` is an
internal adapter (`struct_body.mojo`); struct consumers never import
`mxtree`.

## Migration and catalog

Migration planning is pure and never touches a database:

```mojo
from mxpersist import plan_migration

var plan = plan_migration(old_schema, new_schema)
for step in plan.steps:
    print(step.kind, step.doc, step.member)
if plan.destructive:
    print("refused: drop/change requires an explicit decision")
```

Additive steps (`add_doc`, `add_list`, `add_member`) can be applied by a host;
drops and changes mark the plan destructive.

Catalog metadata records what was installed in each namespace's `mx_meta`
row. `SchemaMeta` carries the owner service, dbschema, version, semantic hash,
installed catalog, generator version, and minimum compatible version.
`catalog_text(columns)` joins generated catalog lines
(`table.column:type:notnull|null`), and `catalog_matches`/`meta_matches`
compare an installed row against expectations. Boot logic that uses these
lives in `mxdb-pg`.

## Faults

A fault is an `Error` whose message starts with `<code>: `. Codes are
`conflict`, `integrity`, `invalid`, `schema`, `limit`, `native`, and `state`.

```mojo
from mxpersist import fault, fault_code

var e = fault("conflict", "EXPECT_REV mismatch")
print(fault_code(e))   # conflict
```

## Module map

| File | Role |
|---|---|
| `fault.mojo` | `fault`, `fault_code` |
| `schema.mojo` | XML schema model (`Schema`, `DocDef`, `Member`, `ListDef`), parser and validator |
| `instance.mojo` | XML instance validation (`validate_instance`, `Validated`, `Ref`, `Unique`) |
| `migration.mojo` | pure `plan_migration` (`MigrationPlan`, `MigrationStep`) |
| `catalog.mojo` | `SchemaMeta` and catalog text helpers |
| `db_store.mojo` | `DBStore` trait, `DbValue`, `DbResult`, `DbError`, status/subcode constants |
| `db_store_contract.mojo` | reusable backend conformance suite (`run_db_contract`) |
| `doc_store.mojo` | `DocStore` trait and request/result types |
| `lease.mojo` | `LeaseStore` trait and `LeaseRow` |
| `struct_schema.mojo` | `Persistable`, `Key`, `Link`, `Row` reflection mapping |
| `struct_body.mojo` | internal row/XML adapter (not part of the consumer API) |
| `struct_store.mojo` | `put_struct`, `get_struct`, `delete_struct`, `struct_key` |

## Testing

```bash
pixi run test
```

Individual tasks: `test-schema`, `test-instance`, `test-struct`,
`test-struct-body`, `test-struct-store`, `test-struct-reject`. The reject suite
compiles bad structs and asserts the expected compile-time messages; it also
checks that consumer-facing struct fixtures stay free of `XMLform`/`mxtree`.

## Status and limits

- The XML path is the primary contract; the struct path is additive.
- Struct slice 1: scalar fields (`String`, `Int`, `Bool`), one key of
  `Key[String]`/`Key[Int]`, and single strong `Link[Target]` links. No
  `Optional`, `List`, or nested structs yet.
- The key must be the first field (a Mojo 1.2.0 comptime limitation).
- `mxpersist` owns contracts only. PostgreSQL DDL generation, execution,
  stores, and the durable host tables live in `mxdb-pg`.

## Further reading

- `docs/struct-schema.md` - the struct-to-schema feasibility study and slice 1 notes.
- `mxdb-pg` - the PostgreSQL implementation of these contracts.
- `mxcore/docs/VISION.md` - the standing vision for the whole family.
