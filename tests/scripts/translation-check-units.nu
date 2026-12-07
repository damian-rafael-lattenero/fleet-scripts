# translation-check-units.nu — the two extractors the parity rules ride:
# `parse -r` reads ONE match per line (no --all in 0.117), so a line with
# two links or two numbers used to lose its second and the parity check
# compared partial sets (the 29/11 fix; the agents-check cure applied).
# kind: unit
use std/assert
use ../../scripts/translation-check.nu ['links', 'numbers']

type Link = record<file: string, anchor: string>
type Links = list<Link>
type NumberText = string
type NumberTexts = list<NumberText>

# 1. links: two targets on ONE line both survive.
let l: Links = (links ["see [a](x/y.md) and [b](z#w.md) end"])
assert equal ($l | get file) ["x/y.md" "z"]
assert equal ($l | get anchor) ["" "w.md"] "the anchor is everything after the first #"
# one link per line still resolves, and no links stays empty
assert equal ((links ["only [one](solo.md)"]) | get file) ["solo.md"]
assert equal ((links ["no links here"]) | get file) []

# 2. numbers: two on one line survive; versions, dates and bare digits.
assert equal (numbers ["v1.2 and 3.4 ship 2026/11/29"]) ["1.2" "2026/11/29" "3.4"]
assert equal (numbers ["nothing numeric here"]) []
# plain-of already stripped inline code: a number inside a span does not count
assert equal (numbers ["keep `v9.9` untouched"]) []

print "translation-check-units ok"
