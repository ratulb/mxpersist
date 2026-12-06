"""Schema catalog metadata and verification helpers (pure, no I/O).

`generate_ddl` records a `SchemaMeta` in each service namespace's `mx_meta`
row. Boot compares that row against the expected catalog without re-parsing
the DDL: semantic hash and installed catalog are separate from the generator
version so a generator upgrade alone is not treated as drift.
"""

comptime GENERATOR_VERSION = "mxddl-1"


struct SchemaMeta(Copyable, Movable):
    """The `mx_meta` row describing one resolved service namespace."""

    var owner_service: String
    var dbschema: String
    var version: Int
    var semantic_hash: String
    var installed_catalog: String
    var generator_version: String
    var min_compatible: String

    def __init__(out self):
        self.owner_service = String()
        self.dbschema = String()
        self.version = 0
        self.semantic_hash = String()
        self.installed_catalog = String()
        self.generator_version = String(GENERATOR_VERSION)
        self.min_compatible = String(GENERATOR_VERSION)

    def __init__(
        out self,
        owner_service: String,
        dbschema: String,
        version: Int,
        semantic_hash: String,
        installed_catalog: String,
        generator_version: String = GENERATOR_VERSION,
        min_compatible: String = GENERATOR_VERSION,
    ):
        self.owner_service = owner_service.copy()
        self.dbschema = dbschema.copy()
        self.version = version
        self.semantic_hash = semantic_hash.copy()
        self.installed_catalog = installed_catalog.copy()
        self.generator_version = generator_version.copy()
        self.min_compatible = min_compatible.copy()


def catalog_text(columns: List[String]) -> String:
    """Join catalog lines with newlines (the stored `installed_catalog`)."""
    var out = String()
    for i in range(len(columns)):
        if i > 0:
            out += "\n"
        out += columns[i]
    return out^


def catalog_lines(text: String) -> List[String]:
    """Split a stored catalog back into lines, dropping empty entries."""
    var out = List[String]()
    for line in text.split("\n"):
        if line.byte_length() > 0:
            out.append(String(line))
    return out^


def format_catalog_row(
    table: String, column: String, type: String, nullable: Bool
) -> String:
    """One catalog line: `table.column:type:notnull|null`."""
    return table + "." + column + ":" + type + (":null" if nullable else ":notnull")


def catalog_matches(expected: List[String], installed: String) -> Bool:
    """Exact comparison against the deterministic generated order."""
    if len(expected) == 0:
        return installed.byte_length() == 0
    return installed == catalog_text(expected)


def meta_matches(
    meta: SchemaMeta, owner_service: String, dbschema: String, semantic_hash: String
) -> Bool:
    """True when the stored identity fields match what boot expects."""
    return (
        meta.owner_service == owner_service
        and meta.dbschema == dbschema
        and meta.semantic_hash == semantic_hash
    )
