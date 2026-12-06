from mxtree import XMLform
from mxpersist.struct_schema import Key, Persistable


@fieldwise_init
struct TwoKeys(Persistable):
    comptime doc_name = String("two_keys")
    var a: Key[String]
    var b: Key[Int]

    @staticmethod
    def from_body(root: XMLform) raises -> Self:
        _ = root
        return Self(Key[String](""), Key[Int](0))


def main():
    _ = TwoKeys.doc_def()
