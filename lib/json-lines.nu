# lib/json-lines.nu — the one JSON-lines parse both the ledger and the
# scanner need: one JSON object per line, garbage dropped. 0.117's `from
# json` is LENIENT — a non-JSON line comes back as the string itself, so
# the record filter is what makes the parse honest (measured 24/11 twice:
# secret-scan's trufflehog output and ram-clean's ledger).
export def record-lines [text: string]: nothing -> list<any> {
    $text
    | lines
    | where {|l| ($l | str trim | is-not-empty) }
    | each {|l| try { $l | from json } catch { null } }
    | where {|o| ($o | describe) =~ '^record' }
}

# json-or-null: parse JSON text and answer it ONLY in the wanted shape, null
# otherwise. `from json` is LENIENT (a non-JSON body answers the string
# itself, measured 24/11 — twice), so the shape check is the honesty: a
# garbage or wrong-shaped body never reaches a typed caller as a string.
# The caller owns the null branch — its own honest degrade line, default or
# exit, per surface.
export def json-or-null [shape: string]: string -> any {
    let parsed: any = (try { $in | from json } catch { null })
    let d: string = ($parsed | describe)
    # an array of uniform records DESCRIBES AS TABLE (measured 29/11 on the
    # brain's memory recent: `table<id: int, kind: string, ...>`), so a
    # "list" payload accepts both prefixes; other shapes match as asked.
    let listish: bool = (($d starts-with "list") or ($d starts-with "table"))
    let want: bool = (if ($shape == "list") { $listish } else { ($d starts-with $shape) })
    if $want { $parsed } else { null }
}
