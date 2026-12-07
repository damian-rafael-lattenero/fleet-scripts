# kb-freshness unit: the freshness classifier is pure — an age over the
# threshold produces exactly one sentence, the threshold itself stays silent.
# The git read and the clock stay in the edge (freshness-warning), which the
# machine-scripts e2e journey exercises against the live mirror.
#
# aliases: strict
# kind: unit
use std/assert

type SelfPath = path
type Text = string
type AgeDays = int
type StaleDays = int

const SELF: SelfPath = (path self)

def core-suite []: nothing -> nothing {
    source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'hooks' 'kb-freshness.nu')
    let stale: Text = (stale-warning 22 21)
    assert ($stale | str starts-with '⚖️ nushell-kb mirror is 22 days old') 'the warning names the measured age'
    assert ($stale | str contains 'update-kb.nu') 'the warning names the repair command'
    assert ($stale | str contains 'rag_query') 'the warning names what stays fresh'
    assert equal (stale-warning 21 21) '' 'the threshold itself is not stale'
    assert equal (stale-warning 20 21) '' 'a younger mirror is silent'
    assert equal (stale-warning 0 21) '' 'a fresh mirror is silent'
    assert equal ((stale-warning 30 30) | is-empty) true 'the boundary belongs to fresh'
    assert ((stale-warning 31 30) | str contains '31 days old') 'one day over the boundary speaks'
    assert ((stale-warning 100 30) | str contains '100 days old') 'the age is rendered from the input, not a constant'
}

core-suite
print 'kb-freshness core ok — the stale threshold and the warning sentence hold'
