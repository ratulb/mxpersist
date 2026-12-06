from mxtree import XMLform
from mxpersist.struct_schema import Key, Persistable


@fieldwise_init
struct BadType(Persistable):
    comptime doc_name = String("bad_type")
    var id: Key[String]
    var ratio: Float64

    @staticmethod
    def from_body(root: XMLform) raises -> Self:
        _ = root
        return Self(Key[String](""), 0.0)


def main():
    _ = BadType.doc_def()
