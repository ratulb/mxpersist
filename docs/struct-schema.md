# Struct-to-schema feasibility study

What it would take to generate DDL from Mojo structs, next to the XML schema
path. The implemented slice is described in the README; this document keeps
the design space and the open decisions.

Status (verified against the code): **slice 1 is implemented** — scalar
fields (`String`, `Int`, `Bool`), a `Key[String]`/`Key[Int]` key as the first
field, one strong `Link[Target]`, reflected `doc_def()`/`to_row()`, and the
`struct-ddl` CLI in mxdb-pg. Everything beyond that in this document —
`Optional`, `List`, nested child structs, `Bytes`/`Uuid`/`Decimal`/
`Timestamp` wrappers, metadata placement rules, a nesting-depth bound — is
**design, not current behaviour**, and is marked as such where it appears.

## Scope and isolation

The XML path stays exactly as it is: `parse_schema` -> `Schema` ->
`generate_ddl` -> `PostgresDocStore`, with canonical XML as the document body.
The struct path is a separate, additive path:

- new names only (`Persistable`, `Key`, `Link`, `Row`, reflection helpers) in
  `mxpersist` (additive exports; existing exports and behaviour unchanged);
- a CLI in `mxdb-pg` (implemented as `struct-ddl`; see §The CLI below).

## Verdict

| Goal | Feasibility | Slice 1 status | Note |
|---|---|---|---|
| Read a struct's shape at compile time | High | **Implemented** | `reflect[T]` (verified on this repo's pinned Mojo 1.3.0) exposes field count, names, types, offsets |
| Opt-in structs through a `Persistable` trait | High | **Implemented** | Consumers conform; the trait's provided `doc_def()` reflects `Self` |
| Enforce schema rules at compile time | High | **Implemented (slice-1 subset)** | `comptime assert` fails compilation with a message naming the field |
| Nested structs as child tables | Medium-high | Design only | Works with the current `Schema` model if each child is its own document with a link to the parent; body ownership must be decided |
| CLI over a source directory or `.mojoc` | Medium | **Implemented** (`struct-ddl`, mxdb-pg) | Reflection is compile-time only, so the CLI compiles a small harness |
| Fully automatic mapping of arbitrary structs | Low | Design stance, unchanged | No field annotations, private and std internals are visible, semantics are not inferable |

The practical result is a toolkit for opt-in, annotated structs, not a generic
ORM.

## What Mojo reflection provides

Reference: <https://mojolang.org/docs/manual/metaprogramming/reflection/>.

`reflect[T]` resolves to `Reflected[T]`, usable in compile-time code:

- `name()`, `base_name()`
- `field_count()`, `field_names()`, `field_types()`
- `Field["name"]` for the type of a named field (the older lowercase
  `field[...]` spelling is deprecated in Mojo 1.3)
- `field_ref[index](value)` for per-field references (the form slice 1 uses)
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

Consumers conform their struct to the trait in `mxpersist`
(`mxpersist/struct_schema.mojo`). The shape that shipped in slice 1 is:

    trait Persistable:
        comptime doc_name: String          # required: the document name

        @staticmethod
        def doc_def() -> DocDef: ...       # provided: reflects Self, checks
                                           # the slice-1 rules, returns DocDef

        @staticmethod
        def from_row(row: Row) raises -> Self: ...   # required

        def to_row(self) -> Row: ...       # provided: reflects Self

(This supersedes the sketch this study originally carried — a provided
`descriptor() -> StructSchema`. The shipped provided method is `doc_def()`
returning the XML path's `DocDef`, so `generate_ddl` consumes both sources
unchanged. Because `doc_def` is a trait method, it has direct access to
`Self` without an extra type parameter.)

### Enforced by the trait in slice 1 (via `comptime assert`)

These checks fail compilation with a message naming the field:

1. The struct has at least one field and a non-empty `doc_name`.
2. The **first** field is the key (`Key[T]`), and no later field is a key —
   slice 1's form of "exactly one key" (a comptime loop cannot accumulate a
   count, so the key's position is fixed instead; see the comment in
   `struct_schema.mojo`).
3. The key type is `String` or `Int` (`Key[String]`/`Key[Int]`, mapping to
   schema field types `text`/`int`).
4. Every other field is `String`, `Int`, `Bool`, or a single strong
   `Link[Target]` with `Target: Persistable`; anything else fails with
   "unsupported field type … (slice 1: String, Int, Bool)".
5. `to_row` asserts every field type is `Writable`.

Struct field names are unique by the language itself; the trait does not
re-check them against schema identifier rules.

### Designed but not implemented

The wider rule set considered for later slices — *not* enforced today:

- a `uuid` key type, and `Bytes`/`Uuid`/`Decimal[p,s]`/`Timestamp` wrapper
  field types;
- `Optional[T]` (nullable) and `List[T]` (embedded list, or child documents
  for `List[Child]`) fields, and nested `Persistable` child structs as fields;
- metadata placement rules (`unique` on top-level scalars, `Ref` only on
  link fields, `Optional` not on child fields);
- schema-identifier checks (`[a-z_][a-z0-9_]*` and friends from
  `mxpersist/schema.mojo`, which the XML path runs but the struct trait
  currently does not);
- a nesting-depth bound (for example 8) to cut recursive struct types;
- forcing every `Link` target's key checks by instantiating its `doc_def()`
  (today `Link[Target]` requires `Target: Persistable`; the target's key
  rules run when its own `doc_def()` is used).

One design constraint behind the wrapper types above: reflection cannot see
wrapper parameters directly, so wrapper types would carry their metadata as
comptime members (for example `Decimal[precision, scale]`), read through
`conforms_to` plus `field_ref` access. Slice 1's `Key`/`Link` already work
this way (`field_type` / `target_doc_name` comptime members).

## Mapping

| Mojo field | Schema member | DDL | Slice 1 |
|---|---|---|---|
| `String` | field `text` | `text COLLATE "C"` column | implemented |
| `Int` | field `int` | text column with the existing canonical-int check | implemented |
| `Bool` | field `bool` | text column, value kept canonical | implemented |
| `Bytes`, `Timestamp`, `Uuid`, `Decimal[p,s]` | matching field type | text column, value kept canonical | design (schema field types exist on the XML path; struct mapping not implemented) |
| `Optional[T]` | field with `required=false` | nullable column | design |
| `List[T]` scalar | list | embedded `<list>` | design |
| `List[Child]` | child document | child table, many rows per parent | design |
| `Child` (nested struct) | child document | child table, one row per parent | design |
| `Link[Target]` | link | FK column or link table, per `many`/`weak` | single strong link implemented (target key as text, `required=true`, no `many`/`weak`) |

## Nested structs as child tables

_Design — not implemented in slice 1 (nested struct fields are rejected; only
`Link` fields exist). The substrate claims below are about the current
`Schema`/`generate_ddl` model that nested support would build on._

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
(In slice 1 this is settled by construction: there are no child structs, and
`struct_body` renders only the parent's own row fields as elements.) For
nested support, two consistent options:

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

## The CLI (mxdb-pg) — implemented

Reflection cannot run in a deployed binary, so the CLI compiles a harness.
Implemented in mxdb-pg as `struct-ddl` (`tools/struct_ddl.mojo`,
`mxdb_pg/struct_cli.mojo`):

    struct-ddl --struct <module.Type> [-I <path>]... [--emit ddl|schema]
               [--pg-schema <name>] [--apply]

Without `--emit`/`--apply` it prints the DDL script. `--emit schema` prints
a one-line semantic text of the derived schema instead; `--apply` executes
the DDL against Postgres using `MX_PG_HOST`, `MX_PG_PORT`, `MX_PG_USER`,
`MX_PG_PASSWORD`, `MX_PG_DATABASE`, `MX_PG_CA`.

Inputs are import search paths. `-I` accepts either a source directory
(`-I src`) or a precompiled package (`-I dist/mxtree.mojoc`, produced by
`mojo precompile`; a `.mojoc` is passed to `mojo run` via its parent
directory).

Flow (as implemented):

1. Validate the struct path (dotted identifiers) and each `-I` path
   (the harness is generated text, so only identifier-safe input is spliced
   into it).
2. Generate the harness at `build/struct_ddl/harness.mojo` (in mxdb-pg's
   gitignored `build/`): it imports the struct and calls `doc_def()`,
   printing `D|<doc>|<key>` followed by one `M|<name>|<type>|<required>`
   line per member.
3. Run it with `mojo run -I ... build/struct_ddl/harness.mojo`.
4. Parse the descriptor lines into a `DocDef` and a version-1 `Schema`
   (name = doc name, hash over the semantic text).
5. Print the schema text (`--emit schema`) or the DDL via `generate_ddl`.

Constraints and known limits:

- The user's package and its dependencies must resolve in the CLI's
  environment (`mxtree`, `mxpersist`, `flare`, ...), or be passed as extra
  `-I` paths.
- A `.mojoc` must be built with a compatible Mojo version.
- `comptime assert` failures surface as harness compile errors (the CLI
  reports `struct-ddl: harness failed:` followed by the compiler output).
- Descriptor member types accepted by the parser are only `text`, `int`,
  and `bool`: the descriptor format carries no member kind/target, so a
  `Link` field (whose member type is empty) is currently rejected with
  "unsupported descriptor type". Scalar structs work end to end; link
  support in the CLI is outstanding.
- This is the same "generate a runner, build it, run it, parse the output"
  pattern the test suites already use, so it adds no new machinery.

## Where the source lives

| Piece | Location |
|---|---|
| `Persistable` trait, `Key`/`Link`/`Row`, reflection helpers | `mxpersist` (`mxpersist/struct_schema.mojo`) |
| DDL emission | `mxdb-pg` (`mxdb_pg/ddl.mojo`, `generate_ddl`) |
| CLI harness generator and command | `mxdb-pg` (`mxdb_pg/struct_cli.mojo`, `tools/struct_ddl.mojo`) |
| User structs | the consumer's package |
| Generated harness | `build/struct_ddl/harness.mojo` (gitignored `build/`) |

## Risks

1. Reflection API instability. Pin Mojo and test on upgrade.
2. Private and std fields. Only opt-in `Persistable` types are walked; std
   collections are classified before recursion.
3. No field annotations. Metadata must live in wrapper types or the trait.
4. Compile-time cost. Depth limits and a field cap keep unrolling bounded.
5. Migrations. A field rename looks like drop plus add and is refused as
   destructive; stable field ids or rename metadata would be needed later.
6. Child body ownership (see above) affects what `mx_body` means for parents.
