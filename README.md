# mxpersist

Persistence contracts shared by the mx DB providers: the XML schema model,
instance validation, migration planning, installed-schema catalog metadata,
and persistence faults.

XML/JSON primitives come from [`mxtree`](https://github.com/ratulb/mxtree).
PostgreSQL DDL generation and schema execution belong to `mxdb-pg`; assembly
belongs to `mxcore`.

```bash
pixi run test
```
