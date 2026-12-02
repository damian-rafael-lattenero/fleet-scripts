# table-style.nu — the shared table theme is closed, row-separated and stable.
use std/assert
use ../../lib/table-style.nu

assert equal $env.config.table.mode "thin"
assert equal $env.config.color_config.header {fg: "#7dcfff", attr: b}
assert equal $env.config.color_config.separator "#565f89"
assert equal $env.config.color_config.row_index {fg: "#bb9af7", attr: b}

let rendered: string = ([[name status]; [alpha ready] [beta waiting]] | table)
let grid: list<string> = ($rendered | ansi strip | lines)
assert ($grid | first | str starts-with "┌") "the grid must have a square closed top"
assert ($grid | last | str starts-with "└") "the grid must have a square closed bottom"
assert equal ($grid | where {|line| $line | str starts-with "├" } | length) 2 "the header and both rows need their own separators"

print "lib/table-style ok"
