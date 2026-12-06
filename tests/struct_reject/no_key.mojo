from mxtree import XMLform
from mxpersist.struct_schema import Persistable


@fieldwise_init
struct NoKey(Persistable):
    comptime doc_name = String("no_key")
    var name: String

    @staticmethod
    def from_body(root: XMLform) raises -> Self:
        _ = root
        return Self(String())


def main():
    _ = NoKey.doc_def()
