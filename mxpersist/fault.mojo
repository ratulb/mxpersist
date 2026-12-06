"""Fault helpers shared by the store, schema and instance modules.

A fault is an `Error` whose message starts with `<code>: `. Codes: conflict
(retryable), integrity, invalid, schema, limit, native, state."""


def fault(code: String, detail: String) -> Error:
    return Error(code + ": " + detail)


def fault_code(e: Error) -> String:
    var s = String(e)
    var b = s.as_bytes()
    for i in range(len(b)):
        if b[i] == 58:  # ':'
            return String(StringSlice(unsafe_from_utf8=b[:i]))
    return String("state")
