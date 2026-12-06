"""Document schema language (v1): parser and static validator.

    <schema name="shop" version="1">
      <document name="customer" key="id">
        <field name="id" type="text"/>
        <field name="name" type="text" required="true"/>
      </document>
      <document name="order" key="id">
        <field name="id" type="text"/>
        <link name="customer" to="customer" required="true" on_delete="restrict"/>
        <field name="status" type="text" enum="new paid shipped"/>
        <field name="total" type="decimal" precision="12" scale="2"/>
        <list name="lines">                       <!-- embedded, ordered -->
          <link name="product" to="product"/>
          <field name="qty" type="int"/>
        </list>
        <link name="tags" to="tag" many="true"/>  <!-- ordered list of keys -->
        <link name="ext" to="actor" weak="true"/> <!-- target outside the store -->
      </document>
    </schema>

Embedded (`field`, `list`) data is owned by the document. A `link` references
another document by key and carries integrity rules; in instances it is just
the target key as text (`<customer>c-17</customer>`).

v1 rules mirror what maps one-to-one onto PostgreSQL:
  * field types: text, int, bool, uuid, decimal(precision,scale), bytes, timestamp
  * keys: one top-level field of type text, int or uuid
  * on_delete: restrict (default), cascade (top-level single links only) or none
    (weak links). set_null is rejected: native SET NULL would not bump `rev`.
  * names: lowercase [a-z_][a-z0-9_]*, at most 40 bytes, not starting with `mx_`,
    no `__` (reserved: generated link tables are named `<doc>__<member>`)

parse_schema() raises a `schema` fault listing EVERY problem, one per line, each
with a locator such as `document 'order' > link 'customer'` (the parser does not
record source positions, so locators are structural, not line:col). XML syntax
errors keep XMLform's own line:col."""
from mxtree import XMLform
from mxtree import canonical
from .fault import fault

comptime MAX_DOCS = 256
comptime MAX_MEMBERS = 128
comptime MAX_NAME = 40


@fieldwise_init
struct Member(Copyable, Movable):
    """A field (kind 0) or a link (kind 1)."""

    var kind: Int
    var name: String
    var type: String  # fields only
    var required: Bool
    var enum_values: List[String]
    var precision: Int
    var scale: Int
    var unique: Bool
    var to: String  # links only
    var many: Bool
    var weak: Bool
    var on_delete: String

    def is_field(self) -> Bool:
        return self.kind == 0

    def is_link(self) -> Bool:
        return self.kind == 1


@fieldwise_init
struct ListDef(Copyable, Movable):
    var name: String
    var members: List[Member]


@fieldwise_init
struct DocDef(Copyable, Movable):
    var name: String
    var key: String
    var members: List[Member]  # top-level fields and links, declaration order
    var lists: List[ListDef]

    def member(self, name: String) -> Optional[Member]:
        for m in self.members:
            if m.name == name:
                return m.copy()
        return None


struct Schema(Movable):
    var name: String
    var version: Int
    var docs: List[DocDef]
    var hash: String  # 16 hex chars, FNV-1a 64 of the canonical schema text

    def __init__(out self):
        self.name = String()
        self.version = 0
        self.docs = List[DocDef]()
        self.hash = String()

    def doc(self, name: String) -> Optional[DocDef]:
        for d in self.docs:
            if d.name == name:
                return d.copy()
        return None


def _ident_ok(s: String) -> Bool:
    var b = s.as_bytes()
    if len(b) == 0 or len(b) > MAX_NAME:
        return False
    for i in range(len(b)):
        var c = b[i]
        var lower = c >= 97 and c <= 122
        var digit = c >= 48 and c <= 57
        if i == 0 and not (lower or c == 95):
            return False
        if not (lower or digit or c == 95):
            return False
    return not s.startswith("mx_") and "__" not in s


def _contains(l: List[String], s: String) -> Bool:
    for x in l:
        if x == s:
            return True
    return False


def _digits(s: String) -> Bool:
    var b = s.as_bytes()
    if len(b) == 0 or len(b) > 9:
        return False
    for c in b:
        if c < 48 or c > 57:
            return False
    return not (len(b) > 1 and b[0] == 48)


def _check_attrs(n: XMLform, allowed: List[String], where: String, mut errs: List[String]):
    for a in n.attributeNames():
        if not _contains(allowed, a):
            errs.append(where + ": unknown attribute '" + a + "'")


def _flag(n: XMLform, name: String, where: String, mut errs: List[String]) -> Bool:
    if not n.hasAttribute(name):
        return False
    var v = n.getAttribute(name, "")
    if v == "true":
        return True
    if v != "false":
        errs.append(where + ": " + name + " must be \"true\" or \"false\"")
    return False


def _no_text(n: XMLform, where: String, mut errs: List[String]):
    if n.text().strip().byte_length() > 0:
        errs.append(where + ": text is not allowed here")


def _is_type(t: String) -> Bool:
    return (
        t == "text" or t == "int" or t == "bool" or t == "uuid"
        or t == "decimal" or t == "bytes" or t == "timestamp"
    )


def _parse_field(n: XMLform, where: String, mut errs: List[String]) raises -> Member:
    _check_attrs(n, ["name", "type", "required", "unique", "enum", "precision", "scale"], where, errs)
    _no_text(n, where, errs)
    if len(n.children()) > 0:
        errs.append(where + ": a field has no children")
    var t = n.getAttribute("type", "")
    if not n.hasAttribute("type"):
        errs.append(where + ": missing type")
    elif not _is_type(t):
        errs.append(where + ": unknown type '" + t + "' (text int bool uuid decimal bytes timestamp)")
    var m = Member(0, n.getAttribute("name", ""), t, False, List[String](), 0, 0, False, String(), False, False, String())
    m.required = _flag(n, "required", where, errs)
    m.unique = _flag(n, "unique", where, errs)
    if n.hasAttribute("enum"):
        if t != "text":
            errs.append(where + ": enum is only allowed on text fields")
        for tok in n.getAttribute("enum", "").split():
            var s = String(tok)
            if _contains(m.enum_values, s):
                errs.append(where + ": duplicate enum value '" + s + "'")
            else:
                m.enum_values.append(s)
        if len(m.enum_values) == 0:
            errs.append(where + ": enum lists no values")
    if t == "decimal":
        var p = n.getAttribute("precision", "")
        var sc = n.getAttribute("scale", "0")
        if not _digits(p) or Int(p) < 1 or Int(p) > 38:
            errs.append(where + ": decimal needs precision 1..38")
        elif not _digits(sc) or Int(sc) > Int(p):
            errs.append(where + ": decimal scale must be 0..precision")
        else:
            m.precision = Int(p)
            m.scale = Int(sc)
    elif n.hasAttribute("precision") or n.hasAttribute("scale"):
        errs.append(where + ": precision/scale only apply to decimal")
    return m^


def _parse_link(n: XMLform, where: String, in_list: Bool, mut errs: List[String]) -> Member:
    _check_attrs(n, ["name", "to", "required", "many", "weak", "on_delete"], where, errs)
    _no_text(n, where, errs)
    if len(n.children()) > 0:
        errs.append(where + ": a link has no children")
    if not n.hasAttribute("to"):
        errs.append(where + ": missing to")
    var m = Member(1, n.getAttribute("name", ""), String(), False, List[String](), 0, 0, False, n.getAttribute("to", ""), False, False, String("restrict"))
    m.required = _flag(n, "required", where, errs)
    m.many = _flag(n, "many", where, errs)
    m.weak = _flag(n, "weak", where, errs)
    if m.weak:
        m.on_delete = "none"
    if n.hasAttribute("on_delete"):
        var od = n.getAttribute("on_delete", "")
        if od == "set_null":
            errs.append(where + ": on_delete=set_null is not supported in v1")
        elif od != "restrict" and od != "cascade" and od != "none":
            errs.append(where + ": on_delete must be restrict, cascade or none")
        else:
            if m.weak and od != "none":
                errs.append(where + ": a weak link must have on_delete none")
            elif not m.weak and od == "none":
                errs.append(where + ": on_delete=none is only for weak links")
            m.on_delete = od
    if m.on_delete == "cascade" and (m.many or in_list):
        errs.append(where + ": cascade is only allowed on top-level single links")
    return m^


def _register(mut seen: List[String], name: String, where: String, mut errs: List[String]):
    if not _ident_ok(name):
        errs.append(where + ": bad name '" + name + "' (lowercase [a-z_][a-z0-9_]*, at most 40 bytes, no mx_ prefix, no '__')")
    elif _contains(seen, name):
        errs.append(where + ": duplicate name '" + name + "'")
    else:
        seen.append(name)


def _fnv1a64_hex(text: String) -> String:
    var h = UInt64(0xCBF29CE484222325)
    for b in text.as_bytes():
        h = (h ^ UInt64(b)) * UInt64(0x100000001B3)
    var digits = "0123456789abcdef"
    var out = String()
    for i in range(16):
        var nib = Int((h >> UInt64(60 - 4 * i)) & 0xF)
        out += String(digits[byte=nib])
    return out^


def validate_schema(root: XMLform) raises -> List[String]:
    """All static problems in a schema document (empty list = valid)."""
    var s = Schema()
    return _build(root, s)


def _build(root: XMLform, mut out: Schema) raises -> List[String]:
    var errs = List[String]()
    if String(root.tag()) != "schema":
        errs.append("root element must be <schema>")
        return errs^
    _check_attrs(root, ["name", "version"], "schema", errs)
    _no_text(root, "schema", errs)
    var sname = root.getAttribute("name", "")
    if not _ident_ok(sname):
        errs.append("schema: bad or missing name '" + sname + "'")
    var ver = root.getAttribute("version", "")
    if not _digits(ver) or Int(ver) < 1:
        errs.append("schema: version must be a positive integer")
    else:
        out.version = Int(ver)
    out.name = sname
    var docs = root.children()
    if len(docs) == 0:
        errs.append("schema: no documents defined")
    if len(docs) > MAX_DOCS:
        errs.append("schema: more than " + String(MAX_DOCS) + " documents")
    var doc_names = List[String]()
    for d in docs:
        if String(d.tag()) != "document":
            errs.append("schema: unexpected <" + String(d.tag()) + ">, only <document> is allowed")
            continue
        var dname = d.getAttribute("name", "")
        var where = "document '" + dname + "'"
        _register(doc_names, dname, "schema > " + where, errs)
        _check_attrs(d, ["name", "key"], where, errs)
        _no_text(d, where, errs)
        var members = List[Member]()
        var lists = List[ListDef]()
        var names = List[String]()
        var n_members = 0
        for c in d.children():
            var tag = String(c.tag())
            var cname = c.getAttribute("name", "")
            n_members += 1
            if tag == "field":
                var w = where + " > field '" + cname + "'"
                _register(names, cname, w, errs)
                members.append(_parse_field(c, w, errs))
            elif tag == "link":
                var w = where + " > link '" + cname + "'"
                _register(names, cname, w, errs)
                members.append(_parse_link(c, w, False, errs))
            elif tag == "list":
                var w = where + " > list '" + cname + "'"
                _register(names, cname, w, errs)
                _check_attrs(c, ["name"], w, errs)
                _no_text(c, w, errs)
                var lm = List[Member]()
                var lnames = List[String]()
                var kids = c.children()
                if len(kids) == 0:
                    errs.append(w + ": a list needs at least one field or link")
                for k in kids:
                    var kt = String(k.tag())
                    var kn = k.getAttribute("name", "")
                    var kw = w + " > " + kt + " '" + kn + "'"
                    if kt == "field":
                        _register(lnames, kn, kw, errs)
                        var lf = _parse_field(k, kw, errs)
                        if lf.unique:
                            errs.append(kw + ": unique is only allowed on top-level fields")
                        lm.append(lf^)
                    elif kt == "link":
                        _register(lnames, kn, kw, errs)
                        lm.append(_parse_link(k, kw, True, errs))
                    else:
                        errs.append(w + ": unexpected <" + kt + "> (lists hold only fields and links; nested lists are not supported)")
                lists.append(ListDef(cname, lm^))
            else:
                errs.append(where + ": unexpected <" + tag + ">")
        if n_members > MAX_MEMBERS:
            errs.append(where + ": more than " + String(MAX_MEMBERS) + " members")
        var key = d.getAttribute("key", "")
        if not d.hasAttribute("key"):
            errs.append(where + ": missing key")
        else:
            var found = False
            for m in members:
                if m.name == key:
                    found = True
                    if not m.is_field():
                        errs.append(where + ": key '" + key + "' must be a field, not a link")
                    elif not (m.type == "text" or m.type == "int" or m.type == "uuid"):
                        errs.append(where + ": key '" + key + "' must be text, int or uuid, not " + m.type)
                    elif len(m.enum_values) > 0:
                        errs.append(where + ": key '" + key + "' must not have an enum")
            if not found:
                errs.append(where + ": key '" + key + "' is not a top-level field of this document")
        out.docs.append(DocDef(dname, key, members^, lists^))
    # link targets and cascade cycles need every document known
    for d in out.docs:
        for m in d.members:
            if m.is_link() and not m.weak and not _contains(doc_names, m.to):
                errs.append("document '" + d.name + "' > link '" + m.name + "': target document '" + m.to + "' does not exist")
        for l in d.lists:
            for m in l.members:
                if m.is_link() and not m.weak and not _contains(doc_names, m.to):
                    errs.append("document '" + d.name + "' > list '" + l.name + "' > link '" + m.name + "': target document '" + m.to + "' does not exist")
    _cascade_cycles(out, errs)
    return errs^


def _cascade_cycles(s: Schema, mut errs: List[String]):
    """Deleting T cascades to every D with a cascade link to T. Flag cycles."""
    var n = len(s.docs)
    # edge t -> d  (index based)
    var color = List[Int](length=n, fill=0)  # 0 new, 1 on stack, 2 done
    var reported = False
    for start in range(n):
        if color[start] != 0 or reported:
            continue
        var stack = List[Int]()
        var iters = List[Int]()
        stack.append(start)
        iters.append(0)
        color[start] = 1
        while len(stack) > 0 and not reported:
            var t = stack[len(stack) - 1]
            var i = iters[len(iters) - 1]
            # find next dependent d (doc with cascade link to docs[t]) at or after i
            var nxt = -1
            var j = i
            while j < n and nxt < 0:
                for m in s.docs[j].members:
                    if m.is_link() and m.on_delete == "cascade" and m.to == s.docs[t].name:
                        nxt = j
                        break
                j += 1
            iters[len(iters) - 1] = j
            if nxt < 0:
                color[t] = 2
                _ = stack.pop()
                _ = iters.pop()
            elif color[nxt] == 1:
                errs.append("cascade cycle through documents '" + s.docs[nxt].name + "' and '" + s.docs[t].name + "'")
                reported = True
            elif color[nxt] == 0:
                color[nxt] = 1
                stack.append(nxt)
                iters.append(0)


def parse_schema(var text: String) raises -> Schema:
    """Parse and validate. Raises `schema: ...` listing every problem."""
    var root = XMLform.parse(text^)
    var s = Schema()
    var errs = _build(root, s)
    if len(errs) > 0:
        var msg = String()
        for i in range(len(errs)):
            if i > 0:
                msg += "\n"
            msg += errs[i]
        raise fault("schema", msg)
    s.hash = _fnv1a64_hex(canonical(root))
    return s^
