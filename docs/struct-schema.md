# Struct-to-schema feasibility study

Status: study only. No code changes. This document records what it would take to
generate DDL from Mojo structs, next to the existing XML schema path.

## Scope and isolation

The XML path stays exactly as it is: `parse_schema` -> `Schema` ->
`generate_ddl` -> `PostgresDocStore`, with canonical XML as the document body.
The struct path is a separate, additive path:

- new names only (`Persistable`, descriptor types, reflection helpers) in
  `mxpersist`;
- a new CLI in `mxdb-pg`;
- no change to existing exports or behavior.

`mxcore` and `mxlang` consume pinned revisions and are not affected by this
work. Nothing here changes how they parse XML or use `mxtree`.

## Verdict

| Goal | Feasibility | Note |
|---|---|---|
| Read a struct's shape at compile time | High | `reflect[T]` in Mojo 1.2.0 exposes field count, names, types, offsets |
| Opt-in structs through a `Persistable` trait | High | Consumers conform; the trait's provided method reflects `Self` |
| Enforce schema rules at compile time | High | `comptime assert` is supported and fails compilation with a message |
| Nested structs as child tables | Medium-high | Works with the current `Schema` model if each child is its own document with a link to the parent; body ownership must be decided |
| CLI over a source directory or `.mojoc` | Medium | Reflection is compile-time only, so the CLI must compile a small harness |
| Fully automatic mapping of arbitrary structs | Low | No field annotations, private and std internals are visible, semantics are not inferable |

The practical result is a toolkit for opt-in, annotated structs, not a generic
ORM.

## What Mojo reflection provides (1.2.0)

Reference: <https://mojolang.org/docs/manual/metaprogramming/reflection/>.

`reflect[T]` resolves to `Reflected[T]`, usable in compile-time code:

- `name()`, `base_name()`
- `field_count()`, `field_names()`, `field_types()`
- `field["name"]` and `field[index]`
- `field_ref[index](value)` for per-field references
- `field_offset[name=...]()` and `field_offset[index=...]()`

Iteration uses `comptime for`, so the loop is fully unrolled during
compilation. `conforms_to(type, Trait)` lets code classify a field type at
compile time. `materialize[...]()` turns a compile-time value into a runtime
one.

Limits that shape the design:

- No runtime reflection. A running program cannot inspect a struct type.
- No field annotations. Names, types and offsets are exposed; nothing else.
- Private fields are visible. `Optional[T]` appears as `_value: Variant[...]`,
  `Dict` as `_table`/`_order`.
- Aliases resolve to underlying types; `Int` prints as `SIMD[DType.int, 1]`.
  String matching on type names is fragile.
- The feature is new and the manual warns it is incomplete and may change.
  Pin the Mojo version.

## The `Persistable` trait

Consumers conform their struct to a trait in `mxpersist`:

    trait Persistable:
        comptime def descriptor() -> StructSchema:
            # provided: reflects Self, checks the rules, returns the shape
            ...

The trait's provided method reflects `Self` and builds a descriptor. Because it
is a trait method, it has direct access to `Self` without an extra type
parameter.

### Enforced by the trait (via `comptime assert`)

These checks fail compilation with a message naming the struct and field:

1. Exactly one field is marked as the key.
2. The key type is `text`, `int` or `uuid`.
3. Every field type is one of:
   - a supported scalar (`String`, `Int`, `Bool`, `Bytes`, and wrapper types
     for `Uuid`, `Decimal`, `Timestamp`);
   - `Optional[T]` where `T` is a supported scalar;
   - `List[T]` where `T` is a supported scalar or a `Persistable` child;
   - a `Link[Target]` style wrapper where `Target: Persistable`;
   - a child type that conforms to `Persistable`.
4. Unsupported types are rejected: `Dict`, tuples, unions/variants, raw
   pointers and references, function types, and anything that does not conform.
5. Metadata wrappers are only used where they apply: `unique` on top-level
   scalar fields, `Ref` only on link fields, `Optional` not on child fields.
6. Names are unique and valid schema identifiers (the existing
   `[a-z_][a-z0-9_]*` rules from `mxpersist/schema.mojo`).
7. Nesting depth is bounded (for example 8), which also stops recursive struct
   types: a cycle is cut by the depth assert.
8. Every child struct has its own key.

Because reflection cannot see wrapper parameters directly, wrapper types carry
their metadata as comptime members (for example `Decimal[precision, scale]`),
and the trait reads them through `conforms_to` plus `field[...]` access.

## Mapping

| Mojo field | Schema member | DDL |
|---|---|---|
| `String` | field `text` | `text COLLATE "C"` column |
| `Int` | field `int` | text column with the existing canonical-int check |
| `Bool`, `Bytes`, `Timestamp`, `Uuid`, `Decimal[p,s]` | matching field type | text column, value kept canonical |
| `Optional[T]` | field with `required=false` | nullable column |
| `List[T]` scalar | list | embedded `<list>` |
| `List[Child]` | child document | child table, many rows per parent |
| `Child` (nested struct) | child document | child table, one row per parent |
| `Link[Target]` | link | FK column or link table, per `many`/`weak` |

## Nested structs as child tables

Each nested `Persistable` becomes its own document with:

- its own key (decision: nested structs have their own key);
- a required single link to the parent document with `on_delete="cascade"`;
- an optional `ord` field when order matters.

This maps onto the current `Schema` v1 without a v2 extension: a child is just
another document, and the parent-child relation is the child's required FK.
`generate_ddl` already emits the FK column, the `ON DELETE CASCADE` action and
the index, and `referrers` already lists children of a parent.

The open point is body ownership. The current model stores the full document in
`mx_body`, and `validate_instance` rejects child elements it does not know.
Two consistent options:

1. Child data lives only in child rows; the parent body contains scalars only.
   The parent schema has no child member and the relation is implicit in the
   child's FK. This needs no schema change and no duplication.
2. Child XML stays embedded in the parent body and is also written to child
   rows. This duplicates data and requires extending instance validation to
   accept nested `Persistable` elements.

Option 1 is the recommended default; it keeps one source of truth per row.

For `List[Child]`, ordering is kept with an `ord` integer on the child row, or
by a many-link table from parent to child. The first is simpler to write and
query by keyset.

## The CLI (mxdb-pg)

Reflection cannot run in a deployed binary, so a CLI must compile something.
Proposed command:

    mxdb-pg struct-ddl --struct <module.Type> -I <src-dir> [-I <pkg.mojoc> ...]

Inputs are import search paths. `-I` accepts either a source directory
(`-I src`) or a precompiled package (`-I dist/mxtree.mojoc`, produced by
`mojo precompile`), because `mojo run -I <path>` treats both the same way.

Flow:

1. Validate the struct name and import path (identifiers only; the harness is
   generated text).
2. Generate a small harness in `build/` (gitignored): `from <module> import
   <Type>` plus a call that prints the descriptor, one record per line.
3. Run it with the CLI's Mojo environment: `mojo run -I ... harness.mojo`.
4. Parse the descriptor output into `Schema`.
5. Print either the schema or the DDL via `generate_ddl`.

Constraints:

- The user's package and its dependencies must resolve in the CLI's
  environment (`mxtree`, `mxpersist`, `flare`, ...), or be passed as extra
  `-I` paths.
- A `.mojoc` must be built with a compatible Mojo version.
- `comptime assert` failures appear as compiler errors with the assertion
  message; the CLI passes them through unchanged.
- This is the same "generate a runner, build it, run it, parse the output"
  pattern the test suites already use, so it adds no new machinery.

## Where the source lives

| Piece | Location |
|---|---|
| `Persistable` trait, descriptor types, reflection helpers | `mxpersist` |
| DDL emission | `mxdb-pg` (`generate_ddl`) |
| CLI harness generator and command | `mxdb-pg` (`tools/` or `src/`) |
| User structs | the consumer's package |
| Generated harness | `build/` (gitignored) |

## Risks

1. Reflection API instability. Pin Mojo 1.2.0 and test on upgrade.
2. Private and std fields. Only opt-in `Persistable` types are walked; std
   collections are classified before recursion.
3. No field annotations. Metadata must live in wrapper types or the trait.
4. Compile-time cost. Depth limits and a field cap keep unrolling bounded.
5. Migrations. A field rename looks like drop plus add and is refused as
   destructive; stable field ids or rename metadata would be needed later.
6. Child body ownership (see above) affects what `mx_body` means for parents.

## Slice 1 (implemented)

`mxpersist/struct_schema.mojo` adds `KeyLike`, `Key[T]` and `Persistable`.
`Persistable` requires `doc_name` and `from_row(Row)`; `doc_def()` and
`to_row()` are provided by reflection. `Row` is a neutral carrier of named
text fields, so struct consumers never import `mxtree`; `doc_def()` returns
the same `DocDef` the XML schema describes, so `generate_ddl` consumes both
sources unchanged. `tests/test_struct_schema.mojo` covers text- and int-keyed
structs, and `tests/struct_reject.sh` checks that a missing key, two keys, an
unsupported field type and an unsupported key type each fail compilation with
the expected message.

`struct_body.mojo` is the internal XML adapter: it renders a `Row` as the
canonical struct body the XML `DocStore` stores and parses it back,
fail-closed. It is the only struct module importing `mxtree`.
`struct_store.mojo` adds `put_struct`, `get_struct`, `delete_struct` and
`struct_key` over any `DocStore`, tested against an in-memory fake store.
`from_row()` is required from the consumer because Mojo 1.2.0 cannot assign a
converted value into a field of parameterized type (`dst = s` where
`V == String` is known still fails). Reading fields works when they conform
to `Writable`.

Slice 1 limits, to be lifted as Mojo's comptime support allows:

- scalar fields only (`String`, `Int`, `Bool`);
- the key must be the first field, because a comptime loop cannot accumulate a
  count in Mojo 1.2.0 (enforced as "field 0 is the key and no other field is");
- no `Optional`, `List` or nested structs yet; a single strong
  `Link[Target]` link is supported and maps to the existing FK column.

## Spike plan

1. Descriptor dump for one nested struct with scalars, `Optional`, `List` and a
   child, under Mojo 1.2.0.
2. Classification: one wrapper type and `conforms_to` inside `comptime for`.
3. Enforced rules: a failing struct produces the expected compile error.
4. Schema parity: struct-derived DDL equals the hand-written XML schema DDL
   for the same model.
5. Child tables: one nested struct with its own key and a parent FK; check
   cascade and `referrers`.
6. CLI: `struct-ddl` against a source directory and against a `.mojoc`.
