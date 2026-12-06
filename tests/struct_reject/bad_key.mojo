from mxpersist.struct_schema import Key, Persistable


@fieldwise_init
struct BadKey(Persistable):
    comptime doc_name = String("bad_key")
    var id: Key[Bool]


def main():
    _ = BadKey.doc_def()
