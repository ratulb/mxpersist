from mxpersist.struct_schema import Persistable


@fieldwise_init
struct NoKey(Persistable):
    comptime doc_name = String("no_key")
    var name: String


def main():
    _ = NoKey.doc_def()
