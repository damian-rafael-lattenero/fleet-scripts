# session-learn unit: the Stop gate and the shared reply slice — a reply with
# only whitespace publishes nothing, and the tap and the trace carry the same
# capped text. The bus/tap appends and the trace stay in learn
# (machine-scripts proves the hook contract).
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
    source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'hooks' 'session-learn.nu')

    # the gate: silence is data — whitespace is not a reply.
    assert equal (empty-reply? '') true 'an empty reply publishes nothing'
    assert equal (empty-reply? '   ') true 'spaces are not a reply'
    assert equal (empty-reply? ((char newline) + (char tab))) true 'newlines and tabs are not a reply'
    assert equal (empty-reply? 'x') false 'one char is a reply'
    assert equal (empty-reply? ((char newline) + ' text ' + (char newline))) false 'the gate trims before deciding'

    # the slice: exclusive of the cap, no ellipsis.
    assert equal (capped-reply 'abcdef' 5) 'abcde' 'one over the cap drops the tail'
    assert equal (capped-reply 'abcde' 5) 'abcde' 'exactly at the cap is untouched'
    assert equal (capped-reply 'abc' 5) 'abc' 'under the cap is untouched'
    assert equal (capped-reply '' 5) '' 'an empty reply stays empty'
    let width: Width = 8001
    let over: Text = ('x' | fill --width $width --character 'x')
    let capped: Length = ((capped-reply $over 8000) | str length)
    assert equal $capped 8000 'the real 8000 cap is a hard edge'
}

core-suite
print 'session-learn core ok — empty-reply gate and the reply cap hold'
