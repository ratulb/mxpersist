# mxpersist

Persistence contracts shared by the mx DB providers: the XML schema model,
instance validation, migration planning, installed-schema catalog metadata,
and persistence faults.

XML/JSON primitives come from [`mxtree`](https://github.com/ratulb/mxtree).
PostgreSQL DDL generation and schema execution belong to `mxdb-pg`; assembly
belongs to `mxcore`.

## Status

Seeded from `mojobox`'s persistence layer: schema model, instance validation,
migration planning, catalog metadata, and faults. The package is built on
`mxtree.XMLform`.

Consumers still on `mojobox.XMLform` (`mxcore`, `mxdb-pg`) cannot adopt it
until the workspace-wide `mojobox` → `mxtree` cutover; the two `XMLform` types
are distinct. PostgreSQL DDL generation and schema execution live in
`mxdb-pg`.

```bash
pixi run test
```
