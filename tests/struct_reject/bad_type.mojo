from mxpersist.struct_schema import Key, Persistable, Row


@fieldwise_init
struct BadType(Persistable):
    comptime doc_name = String("bad_type")
    var id: Key[String]
    var ratio: Float64

    @staticmethod
    def from_row(row: Row) raises -> Self:
        _ = row
        return Self(Key[String](""), 0.0)


def main():
    _ = BadType.doc_def()
