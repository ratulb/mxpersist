from mxpersist.struct_schema import Key, Persistable, Row


@fieldwise_init
struct TwoKeys(Persistable):
    comptime doc_name = String("two_keys")
    var a: Key[String]
    var b: Key[Int]

    @staticmethod
    def from_row(row: Row) raises -> Self:
        _ = row
        return Self(Key[String](""), Key[Int](0))


def main():
    _ = TwoKeys.doc_def()
