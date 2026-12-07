from mxpersist.struct_schema import Key, Persistable, Row


@fieldwise_init
struct BadKey(Persistable):
    comptime doc_name = String("bad_key")
    var id: Key[Bool]

    @staticmethod
    def from_row(row: Row) raises -> Self:
        _ = row
        return Self(Key[Bool](False))


def main():
    _ = BadKey.doc_def()
