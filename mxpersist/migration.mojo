"""Pure schema migration planning (no Postgres, unit testable).

v1 policy is create-if-empty, match-or-reject. `plan_migration` therefore
reports additive steps but marks any drop/change as destructive; boot refuses
a destructive plan. It never touches the database.
"""

from .schema import Schema, DocDef, ListDef, Member
from .fault import fault


@fieldwise_init
struct MigrationStep(Copyable, Movable):
    var kind: String  # add_doc, drop_doc, add_list, drop_list, add_member, drop_member, change_member
    var doc: String
    var member: String


struct MigrationPlan(Movable):
    var steps: List[MigrationStep]
    var destructive: Bool

    def __init__(out self):
        self.steps = List[MigrationStep]()
        self.destructive = False

    def is_empty(self) -> Bool:
        return len(self.steps) == 0


def _member(doc: DocDef, name: String) -> Optional[Member]:
    for m in doc.members:
        if m.name == name:
            return m.copy()
    return None


def _list(doc: DocDef, name: String) -> Optional[ListDef]:
    for l in doc.lists:
        if l.name == name:
            return l.copy()
    return None


def _same_strings(a: List[String], b: List[String]) -> Bool:
    if len(a) != len(b):
        return False
    for i in range(len(a)):
        if a[i] != b[i]:
            return False
    return True


def _same_member(a: Member, b: Member) -> Bool:
    return (
        a.kind == b.kind
        and a.name == b.name
        and a.type == b.type
        and a.required == b.required
        and a.precision == b.precision
        and a.scale == b.scale
        and a.unique == b.unique
        and a.to == b.to
        and a.many == b.many
        and a.weak == b.weak
        and a.on_delete == b.on_delete
        and _same_strings(a.enum_values, b.enum_values)
    )


def _same_list(a: ListDef, b: ListDef) -> Bool:
    if a.name != b.name or len(a.members) != len(b.members):
        return False
    for i in range(len(a.members)):
        if not _same_member(a.members[i], b.members[i]):
            return False
    return True


def _plan_doc(mut plan: MigrationPlan, old: DocDef, new: DocDef):
    for m in new.members:
        var before = _member(old, m.name)
        if not before:
            plan.steps.append(MigrationStep("add_member", new.name, m.name))
        elif not _same_member(before.value(), m):
            plan.steps.append(MigrationStep("change_member", new.name, m.name))
            plan.destructive = True
    for m in old.members:
        if not _member(new, m.name):
            plan.steps.append(MigrationStep("drop_member", new.name, m.name))
            plan.destructive = True
    for l in new.lists:
        var before = _list(old, l.name)
        if not before:
            plan.steps.append(MigrationStep("add_list", new.name, l.name))
        elif not _same_list(before.value(), l):
            plan.steps.append(MigrationStep("change_member", new.name, l.name))
            plan.destructive = True
    for l in old.lists:
        if not _list(new, l.name):
            plan.steps.append(MigrationStep("drop_list", new.name, l.name))
            plan.destructive = True


def plan_migration(old: Schema, new: Schema) raises -> MigrationPlan:
    """Return additive steps, or mark the plan destructive for drops/changes."""
    var plan = MigrationPlan()
    if old.hash == new.hash:
        return plan^
    if old.name != new.name:
        raise fault("schema", "cannot migrate schema '" + old.name + "' to '" + new.name + "'")
    for d in new.docs:
        var before = old.doc(d.name)
        if not before:
            plan.steps.append(MigrationStep("add_doc", d.name, String()))
        else:
            _plan_doc(plan, before.value(), d)
    for d in old.docs:
        if not new.doc(d.name):
            plan.steps.append(MigrationStep("drop_doc", d.name, String()))
            plan.destructive = True
    return plan^
