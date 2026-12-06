"""Instance validation: does a document body conform to its schema?

    var v = validate_instance(schema, "order", body)   # raises `invalid`
    v.key      # the document key (canonical text)
    v.refs     # every link value: path, target document, target key, weak?
               # (top-level members first, then list members, each in document order)
    v.uniques  # values of top-level `unique` fields (for store-level checks)

Instance shape (data is attribute-free XML; the root tag is the document name):

    <order>
      <id>o1</id>                        field: element text is the value
      <customer>c1</customer>            single link: the target's key
      <status>paid</status>
      <total>12.50</total>
      <lines>                            embedded list: <item> children
        <item><product>p1</product><qty>2</qty></item>
      </lines>
      <tags><ref>t1</ref><ref>t2</ref></tags>   many-link: <ref> children
    </order>

Rules: each member at most once; unknown elements, attributes and stray text are
errors; the key and `required` members must be present; optional members may be
absent (NULL). Parse bodies with parse_canonical() (whitespace is kept, so
`<qty> 2</qty>` is an invalid int, not a valid one). Scalar text must be canonical:

  int        -?digits, no leading zeros, no "-0", fits in 64 bits
  bool       true | false
  uuid       lowercase 8-4-4-4-12 hex
  decimal    exactly `scale` fraction digits, at most `precision` digits, no
             leading zeros, no "-0.00"
  bytes      standard base64 with padding, no whitespace
  timestamp  YYYY-MM-DDTHH:MM:SSZ or YYYY-MM-DDTHH:MM:SS.ffffffZ (UTC, valid date)
  text       any valid text; `enum` restricts it to listed values

Link values must be valid keys of the target (text: 1..512 bytes; int; uuid).
All problems are reported together, one per line, with paths such as
`lines[2]/qty: ...`."""
from mxtree import XMLform
from .schema import Schema, DocDef, Member
from .fault import fault

comptime MAX_ITEMS = 10000
comptime MAX_KEY_BYTES = 512


@fieldwise_init
struct Ref(Copyable, Movable):
    var path: String
    var coll: String  # target document
    var key: String
    var weak: Bool


@fieldwise_init
struct Unique(Copyable, Movable):
    var field: String
    var value: String


struct Validated(Movable):
    var key: String
    var refs: List[Ref]
    var uniques: List[Unique]

    def __init__(out self):
        self.key = String()
        self.refs = List[Ref]()
        self.uniques = List[Unique]()


def ref_via(coll: String, path: String) -> String:
    """Link identity independent of list/ref positions: `lines[2]/product` in an
    order is `order.lines.product`; `tags[1]` is `order.tags`."""
    var out = coll + "."
    var depth = 0
    for c in path.codepoint_slices():
        if c == "[":
            depth += 1
        elif c == "]":
            depth -= 1
        elif depth == 0:
            out += "." if c == "/" else String(c)
    return out^


# ----------------------------------------------------------------- scalars
def _is_digit(c: UInt8) -> Bool:
    return c >= 48 and c <= 57


def _num(b: Span[UInt8, _], start: Int, end: Int) -> Int:
    var v = 0
    for i in range(start, end):
        v = v * 10 + Int(b[i] - 48)
    return v


def valid_int(s: String) -> Bool:
    var b = s.as_bytes()
    var n = len(b)
    var i = 0
    if n > 0 and b[0] == 45:
        i = 1
    var digits = n - i
    if digits < 1 or digits > 19:
        return False
    for j in range(i, n):
        if not _is_digit(b[j]):
            return False
    if digits > 1 and b[i] == 48:
        return False
    if i == 1 and digits == 1 and b[1] == 48:
        return False  # "-0"
    if digits == 19:
        var limit = String("9223372036854775807") if i == 0 else String("9223372036854775808")
        var lb = limit.as_bytes()
        for j in range(19):
            if b[i + j] < lb[j]:
                return True
            if b[i + j] > lb[j]:
                return False
    return True


def _hex(c: UInt8) -> Bool:
    return _is_digit(c) or (c >= 97 and c <= 102)


def valid_uuid(s: String) -> Bool:
    var b = s.as_bytes()
    if len(b) != 36:
        return False
    for i in range(36):
        if i == 8 or i == 13 or i == 18 or i == 23:
            if b[i] != 45:
                return False
        elif not _hex(b[i]):
            return False
    return True


def valid_decimal(s: String, precision: Int, scale: Int) -> Bool:
    var b = s.as_bytes()
    var n = len(b)
    var i = 0
    if n > 0 and b[0] == 45:
        i = 1
    if i >= n:
        return False
    var dot = -1
    var all_zero = True
    for j in range(i, n):
        if b[j] == 46:
            if dot >= 0:
                return False
            dot = j
        elif _is_digit(b[j]):
            if b[j] != 48:
                all_zero = False
        else:
            return False
    var int_digits = (dot if dot >= 0 else n) - i
    var frac = 0 if dot < 0 else n - dot - 1
    if int_digits < 1:
        return False
    if frac != scale:
        return False
    if scale == 0 and dot >= 0:
        return False
    if int_digits > 1 and b[i] == 48:
        return False
    if int_digits + frac > precision:
        return False
    if i == 1 and all_zero:
        return False  # negative zero
    return True


def valid_base64(s: String) -> Bool:
    var b = s.as_bytes()
    var n = len(b)
    if n % 4 != 0:
        return False
    var pad = 0
    if n > 0 and b[n - 1] == 61:
        pad = 1
        if b[n - 2] == 61:
            pad = 2
    for i in range(n - pad):
        var c = b[i]
        var ok = (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or _is_digit(c) or c == 43 or c == 47
        if not ok:
            return False
    return True


def _leap(y: Int) -> Bool:
    return (y % 4 == 0 and y % 100 != 0) or y % 400 == 0


def valid_timestamp(s: String) -> Bool:
    var b = s.as_bytes()
    var n = len(b)
    if n != 20 and n != 27:
        return False
    for i in range(n):
        var c = b[i]
        if i == 4 or i == 7:
            if c != 45:
                return False
        elif i == 10:
            if c != 84:
                return False
        elif i == 13 or i == 16:
            if c != 58:
                return False
        elif i == 19 and n == 27:
            if c != 46:
                return False
        elif i == n - 1:
            if c != 90:
                return False
        elif not _is_digit(c):
            return False
    var y = _num(b, 0, 4)
    var mo = _num(b, 5, 7)
    var d = _num(b, 8, 10)
    if mo < 1 or mo > 12 or d < 1:
        return False
    var dim = 31
    if mo == 4 or mo == 6 or mo == 9 or mo == 11:
        dim = 30
    elif mo == 2:
        dim = 29 if _leap(y) else 28
    if d > dim:
        return False
    return _num(b, 11, 13) <= 23 and _num(b, 14, 16) <= 59 and _num(b, 17, 19) <= 59


def valid_key(type: String, s: String) -> Bool:
    if type == "int":
        return valid_int(s)
    if type == "uuid":
        return valid_uuid(s)
    var n = s.byte_length()
    return n >= 1 and n <= MAX_KEY_BYTES


def _scalar_problem(m: Member, s: String) -> String:
    """Empty string if `s` is a valid value for field `m`, else the reason."""
    var t = m.type
    if t == "text":
        if len(m.enum_values) > 0:
            for v in m.enum_values:
                if v == s:
                    return String()
            return "not one of the enum values: '" + s + "'"
        return String()
    if t == "int":
        return String() if valid_int(s) else "not a canonical int: '" + s + "'"
    if t == "bool":
        return String() if (s == "true" or s == "false") else "not true/false: '" + s + "'"
    if t == "uuid":
        return String() if valid_uuid(s) else "not a lowercase uuid: '" + s + "'"
    if t == "decimal":
        return String() if valid_decimal(s, m.precision, m.scale) else "not a canonical decimal(" + String(m.precision) + "," + String(m.scale) + "): '" + s + "'"
    if t == "bytes":
        return String() if valid_base64(s) else "not canonical base64: '" + s + "'"
    if t == "timestamp":
        return String() if valid_timestamp(s) else "not a canonical UTC timestamp: '" + s + "'"
    return "unknown type " + t


# --------------------------------------------------------------- structure
def _container_ok(n: XMLform, path: String, mut errs: List[String]):
    if n.attributeCount() > 0:
        errs.append(path + ": attributes are not allowed")
    if n.text().strip().byte_length() > 0:
        errs.append(path + ": text is not allowed here")


def _scalar_text(n: XMLform, path: String, mut errs: List[String]) -> Optional[String]:
    if n.attributeCount() > 0:
        errs.append(path + ": attributes are not allowed")
    if len(n.children()) > 0:
        errs.append(path + ": expected a value, found child elements")
        return None
    return n.text()


def _target_key_type(schema: Schema, coll: String) -> String:
    var d = schema.doc(coll)
    if d:
        var dd = d.value().copy()
        var km = dd.member(dd.key)
        if km:
            return km.value().type
    return String("text")


def _check_link_value(
    schema: Schema, m: Member, value: String, path: String,
    mut errs: List[String], mut refs: List[Ref],
):
    if m.weak:
        var n = value.byte_length()
        if n < 1 or n > MAX_KEY_BYTES:
            errs.append(path + ": weak link key must be 1.." + String(MAX_KEY_BYTES) + " bytes")
            return
    else:
        var kt = _target_key_type(schema, m.to)
        if not valid_key(kt, value):
            errs.append(path + ": not a valid " + kt + " key for '" + m.to + "': '" + value + "'")
            return
    refs.append(Ref(path, m.to, value, m.weak))


def _members(
    schema: Schema, members: List[Member], kids: List[XMLform], base: String,
    top_key: String, is_top: Bool,
    mut errs: List[String], mut refs: List[Ref], mut uniques: List[Unique],
    mut key_value: String,
) raises:
    var seen = List[String]()
    for c in kids:
        var name = String(c.tag())
        var path = base + name
        var found = -1
        for i in range(len(members)):
            if members[i].name == name:
                found = i
        if found < 0:
            errs.append(path + ": unknown element")
            continue
        var dup = False
        for s in seen:
            if s == name:
                dup = True
        if dup:
            errs.append(path + ": appears more than once")
            continue
        seen.append(name)
        ref m = members[found]
        if m.is_field():
            var tx = _scalar_text(c, path, errs)
            if not tx:
                continue
            var v = tx.value()
            var problem = _scalar_problem(m, v)
            if problem.byte_length() > 0:
                errs.append(path + ": " + problem)
                continue
            if is_top and name == top_key:
                if not valid_key(m.type, v):
                    errs.append(path + ": invalid key")
                    continue
                key_value = v
            if is_top and m.unique:
                uniques.append(Unique(name, v))
        elif m.many:
            _container_ok(c, path, errs)
            var kids = c.children()
            if len(kids) > MAX_ITEMS:
                errs.append(path + ": more than " + String(MAX_ITEMS) + " refs")
                continue
            if m.required and len(kids) == 0:
                errs.append(path + ": required link list is empty")
            var keys = List[String]()
            for i in range(len(kids)):
                var rp = path + "[" + String(i + 1) + "]"
                if String(kids[i].tag()) != "ref":
                    errs.append(rp + ": expected <ref>, found <" + String(kids[i].tag()) + ">")
                    continue
                var rt = _scalar_text(kids[i], rp, errs)
                if not rt:
                    continue
                var dupkey = False
                for k in keys:
                    if k == rt.value():
                        dupkey = True
                if dupkey:
                    errs.append(rp + ": duplicate ref '" + rt.value() + "'")
                    continue
                keys.append(rt.value())
                _check_link_value(schema, m, rt.value(), rp, errs, refs)
        else:
            var lt = _scalar_text(c, path, errs)
            if lt:
                _check_link_value(schema, m, lt.value(), path, errs, refs)
    for m in members:
        var must = m.required or (is_top and m.name == top_key)
        if must:
            var present = False
            for s in seen:
                if s == m.name:
                    present = True
            if not present:
                errs.append(base + m.name + ": required but missing")


def validate_instance(schema: Schema, coll: String, body: XMLform) raises -> Validated:
    """Check `body` against document type `coll`. Raises `invalid` listing every
    problem; returns the key, link references and unique-field values."""
    var dopt = schema.doc(coll)
    if not dopt:
        raise fault("invalid", "unknown document type '" + coll + "'")
    var d = dopt.value().copy()
    var errs = List[String]()
    var out = Validated()
    if String(body.tag()) != coll:
        errs.append("root element must be <" + coll + ">, found <" + String(body.tag()) + ">")
    _container_ok(body, coll, errs)
    # top-level members; list elements are handled separately below
    var top = List[Member]()
    for m in d.members:
        top.append(m.copy())
    var plain = List[XMLform]()
    var list_nodes = List[XMLform]()
    var list_defs = List[Int]()
    var seen_lists = List[String]()
    for c in body.children():
        var name = String(c.tag())
        var li = -1
        for i in range(len(d.lists)):
            if d.lists[i].name == name:
                li = i
        if li >= 0:
            var dup = False
            for s in seen_lists:
                if s == name:
                    dup = True
            if dup:
                errs.append(name + ": appears more than once")
            else:
                seen_lists.append(name)
                list_nodes.append(c)
                list_defs.append(li)
        else:
            plain.append(c)
    _members(schema, top, plain, String(), d.key, True, errs, out.refs, out.uniques, out.key)
    for k in range(len(list_nodes)):
        var ln = list_nodes[k]
        var ld = d.lists[list_defs[k]].copy()
        var lp = ld.name
        _container_ok(ln, lp, errs)
        var items = ln.children()
        if len(items) > MAX_ITEMS:
            errs.append(lp + ": more than " + String(MAX_ITEMS) + " items")
            continue
        for i in range(len(items)):
            var ip = lp + "[" + String(i + 1) + "]"
            if String(items[i].tag()) != "item":
                errs.append(ip + ": expected <item>, found <" + String(items[i].tag()) + ">")
                continue
            _container_ok(items[i], ip, errs)
            var dummy_key = String()
            var dummy_u = List[Unique]()
            _members(schema, ld.members, items[i].children(), ip + "/", String(), False, errs, out.refs, dummy_u, dummy_key)
    if len(errs) > 0:
        var msg = String()
        for i in range(len(errs)):
            if i > 0:
                msg += "\n"
            msg += errs[i]
        raise fault("invalid", msg)
    return out^
