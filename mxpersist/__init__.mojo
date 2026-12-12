"""Mxpersist: persistence contracts shared by mx DB providers.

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
from .db_store import (
    DBStore,
    DbResult,
    DbValue,
    DbError,
    DB_IDLE,
    DB_TXN,
    DB_FAILED,
    DB_SUB_CONFLICT,
    DB_SUB_MISSING,
    DB_SUB_INTEGRITY,
    DB_SUB_TRANSIENT,
    DB_SUB_INDETERMINATE,
    DB_SUB_DENIED,
    DB_SUB_TYPE,
)
from .doc_store import (
    DocStore,
    GetReq,
    ScanReq,
    RefReq,
    DocRead,
    DocRow,
    ScanPage,
    TxnOp,
    TxnReq,
    TxnResult,
    ConvOpenReq,
    BlobPutReq,
    AppendReq,
    AppendResult,
    RangeReq,
    TranscriptRow,
    TranscriptPage,
    ChainHeadReq,
    BlobGetReq,
    DOC_PUT,
    DOC_DEL,
)

from .lease import LeaseRow, LeaseStore
from .struct_schema import FieldValue, Key, KeyLike, Link, Persistable, Row
from .struct_store import delete_struct, get_struct, put_struct, struct_key
