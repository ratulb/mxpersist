from mxtree import XMLform
from mxpersist.struct_schema import Key, Persistable


@fieldwise_init
struct BadKey(Persistable):
    comptime doc_name = String("bad_key")
    var id: Key[Bool]

    @staticmethod
    def from_body(root: XMLform) raises -> Self:
        _ = root
        return Self(Key[Bool](False))


def main():
    _ = BadKey.doc_def()
