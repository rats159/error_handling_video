package demo

import "core:fmt"
value :: proc(n: $T) -> (string, T) {
    fmt.println(n)
    return "truthy", n
}

main :: proc() {
    x := value(true) or_else "falsy"
    y := value(false) or_else "falsy"

    z := value(&x) or_else "falsy"

    fmt.println(x, y,z)

    v: map[string]int

    foo, ok := v["key"]

    fmt.println(foo, ok)
}