# prompt-learn unit: the two journal gates and the tap's cap — a whitespace
# prompt is not forwarded, a prompt under 12 trimmed chars is not taught, and
# the tap slice never exceeds its cap. The bus append and the trace stay in
# the effectful learn (machine-scripts proves the hook contract).
#
# aliases: strict
# kind: unit
use std/assert

type SelfPath = path
type Text = string
type Flag = bool
type Cap = int
type Width = int
type Length = int

const SELF: SelfPath = (path self)

def core-suite []: nothing -> nothing {
    source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'hooks' 'prompt-learn.nu')

    # the tap: every non-empty prompt, including short ones.
    assert equal (taps? '') false 'an empty prompt is not forwarded'
    assert equal (taps? '    ') false 'whitespace is not a prompt'
    assert equal (taps? 'ok') true 'a short prompt still reaches the tap'
    assert equal (taps? '  x  ') true 'the tap trims before deciding'

    # the bus: a prompt teaches only from 12 trimmed chars.
    assert equal (teaches? '') false 'empty teaches nothing'
    assert equal (teaches? 'ok') false 'two chars teach nothing'
    assert equal (teaches? 'abcdefghijk') false 'eleven chars is below the gate'
    assert equal (teaches? 'abcdefghijkl') true 'twelve chars crosses the gate'
    assert equal (teaches? '            ') false 'twelve spaces trim to nothing'
    assert equal (teaches? '  abcdefghij  ') false 'the gate counts trimmed chars'
    assert equal (teaches? '  abcdefghijkl  ') true 'the trimmed length decides'

    # the tap cap: exclusive of the cap, no ellipsis.
    assert equal (capped-prompt 'abcdef' 5) 'abcde' 'one over the cap drops the tail'
    assert equal (capped-prompt 'abcde' 5) 'abcde' 'exactly at the cap is untouched'
    assert equal (capped-prompt 'abc' 5) 'abc' 'under the cap is untouched'
    assert equal (capped-prompt '' 5) '' 'an empty prompt stays empty'
    let width: Width = 4001
    let over: Text = ('x' | fill --width $width --character 'x')
    let capped: Length = ((capped-prompt $over 4000) | str length)
    assert equal $capped 4000 'the real 4000 cap is a hard edge'
}

core-suite
print 'prompt-learn core ok — tap gate, teach gate and the tap cap hold'
