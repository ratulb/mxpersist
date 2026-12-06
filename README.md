# mxpersist

Persistence contracts shared by the mx DB providers:

- XML schema model (`Schema`, `DocDef`, `Member`, `parse_schema`,
  `validate_schema`);
- instance validation (`validate_instance`, `Validated`, `Ref`, `Unique`);
- migration planning (`MigrationPlan`, `MigrationStep`, `plan_migration`);
- installed-schema catalog metadata (`SchemaMeta`, `catalog_text`, ...);
- persistence faults (`fault`, `fault_code`);
- document and database store contracts (`DocStore`, `DBStore`, `GetReq`,
  `ScanReq`, `RefReq`, `TxnReq`, `TxnOp`, `TxnResult`, `DbValue`, ...);
- service-instance leases (`LeaseStore`, `LeaseRow`).

XML/JSON primitives come from [`mxtree`](https://github.com/ratulb/mxtree).
PostgreSQL DDL generation and execution belong to `mxdb-pg`; assembly belongs to
`mxcore`.

## Status

Seeded from `mojobox`'s persistence layer and now adopted by `mxcore` and
`mxdb-pg`; all three use `mxtree.XMLform`. `mojobox` is retired from those
repos. The package owns contracts only: concrete PostgreSQL stores, the
`mx_lease` table, and query execution live in `mxdb-pg`.

A lease is coordination state, not identity: the node table still supplies a
URL and token. `LeaseStore.now_ms` is the store's clock so hosts do not compare
skewed local clocks, and `renew` is epoch-fenced: a restarted instance gets a
new epoch and the old epoch can no longer renew or release.

```bash
pixi run test
```
