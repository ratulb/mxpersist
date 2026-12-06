"""mxpersist: persistence contracts shared by mx DB providers.

Schema model, instance validation, migration planning, installed-schema
catalog metadata, and persistence faults. XML/JSON primitives come from
`mxtree`; PostgreSQL DDL and execution live in `mxdb-pg`.
"""
from .fault import fault, fault_code
from .schema import (
    DocDef,
    ListDef,
    Member,
    Schema,
    parse_schema,
    validate_schema,
)
from .instance import Ref, Unique, Validated, validate_instance
from .migration import MigrationPlan, MigrationStep, plan_migration
from .catalog import (
    GENERATOR_VERSION,
    SchemaMeta,
    catalog_lines,
    catalog_matches,
    catalog_text,
    format_catalog_row,
    meta_matches,
)
