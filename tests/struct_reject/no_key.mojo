from mxpersist.struct_schema import Persistable, Row


@fieldwise_init
struct NoKey(Persistable):
    comptime doc_name = String("no_key")
    var name: String

    @staticmethod
    def from_row(row: Row) raises -> Self:
        _ = row
        return Self(String())


def main():
    _ = NoKey.doc_def()
