#!/usr/bin/env bash
# Compile-fail checks for mxpersist.Persistable enforcement.
set -u
fail=0

check() {
    local file="$1" want="$2"
    local out
    if out=$(mojo run -I . "$file" 2>&1); then
        echo "  FAIL accepted: $file"
        fail=1
        return
    fi
    if ! grep -q "$want" <<<"$out"; then
        echo "  FAIL wrong message for $file (wanted '$want'):"
        echo "$out"
        fail=1
        return
    fi
    echo "  ok   rejected: $file"
}

check tests/struct_reject/no_key.mojo "first field must be Key"
check tests/struct_reject/two_keys.mojo "exactly one Key"
check tests/struct_reject/bad_type.mojo "unsupported field type"
check tests/struct_reject/bad_key.mojo "unsupported key type"

# Consumer-facing struct code must not depend on the XML document encoding.
if grep -q "XMLform\|mxtree" tests/test_struct_schema.mojo tests/struct_reject/*.mojo; then
    echo "  FAIL struct fixtures mention XMLform/mxtree"
    fail=1
else
    echo "  ok   struct fixtures are XMLform-free"
fi
exit $fail
