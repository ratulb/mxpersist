from mxpersist.struct_schema import Key, Persistable


@fieldwise_init
struct TwoKeys(Persistable):
    comptime doc_name = String("two_keys")
    var a: Key[String]
    var b: Key[Int]


def main():
    _ = TwoKeys.doc_def()
