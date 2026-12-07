# design-guard unit: the hook's two pure decisions and its body assembly.
# design-intent? fires only on an artifact being born or an architecture ask
# (bug fixes, status and chat stay silent); needs-prompt-rag? is the length
# gate, not a keyword list; body-of composes Ladder and laws in that order.
# The hook's live prompt/Write moments are covered by machine-scripts.
#
# aliases: strict
# kind: unit
use std/assert

type SelfPath = path
type Text = string
type Flag = bool
type Body = string

const SELF: SelfPath = (path self)

def core-suite []: nothing -> nothing {
    source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'hooks' 'design-guard.nu')

    # the design moments: a new artifact or an architecture ask.
    assert equal (design-intent? 'haceme un nuevo script que limpie ram') true 'a new Spanish script fires'
    assert equal (design-intent? 'creá un módulo de parsing') true 'a new module fires'
    assert equal (design-intent? 'nuevo comando para el gate') true 'a new command fires'
    assert equal (design-intent? 'refactoré el dispatcher') true 'a refactor fires'
    assert equal (design-intent? 'rediseñá la ingesta') true 'a Spanish redesign fires'
    assert equal (design-intent? 'design the new ingestion module') true 'an English design ask fires'
    assert equal (design-intent? 'redesign the parser') true 'redesign fires'
    assert equal (design-intent? 'la arquitectura del motor') true 'an architecture mention fires'
    assert equal (design-intent? 'arquitectura del motor') true 'the Spanish architecture stem fires'
    assert equal (design-intent? 'write a library for dates') true 'a new library fires'
    assert equal (design-intent? 'build me a new helper') true 'a new helper fires'

    # NOT design moments: the Ladder must not ride every prompt.
    assert equal (design-intent? 'arreglá el bug del scroll') false 'a bug fix is not a design'
    assert equal (design-intent? 'fix the failing test') false 'a repair is not a design'
    assert equal (design-intent? 'cómo va el deploy?') false 'a status question is not a design'
    assert equal (design-intent? 'me encanta como quedó') false 'chat is not a design'
    assert equal (design-intent? 'add a case to the existing test') false 'an addition to an existing artifact is not a birth'
    assert equal (design-intent? '') false 'an empty prompt never designs'

    # the retrieval gate: TRIMMED length >= 12, no keyword list.
    assert equal (needs-prompt-rag? 'ok') false 'a two-char prompt is trivia'
    assert equal (needs-prompt-rag? 'abcdefghijk') false 'eleven chars is below the gate'
    assert equal (needs-prompt-rag? 'abcdefghijkl') true 'twelve chars crosses the gate'
    assert equal (needs-prompt-rag? '            ') false 'twelve spaces trim to nothing'
    assert equal (needs-prompt-rag? '  abcdefghij  ') false 'the gate trims before counting'
    assert equal (needs-prompt-rag? '  abcdefghijkl  ') true 'the trimmed length decides'

    # the body: Ladder for a design, laws alone for work, both when hits exist.
    let ladderOnly: Body = (body-of true '')
    assert ($ladderOnly | str starts-with '🪜 DENOTATIONAL LADDER') 'the Ladder opens the design body'
    assert ($ladderOnly | str contains 'HOMOMORPHISM CHECK') 'the Ladder carries the law check'
    assert ($ladderOnly | str ends-with 'minimal, typed, tested.') 'the Ladder closes on the code step'
    assert equal (body-of false '') '' 'no design and no law hit emits nothing'
    assert equal (body-of false 'LAW TEXT') 'LAW TEXT' 'a work prompt gets the laws alone'
    let both: Body = (body-of true 'CANON NOW — top hits')
    assert ($both | str ends-with 'CANON NOW — top hits') 'the laws follow the Ladder'
    assert ($both | str contains ((char nl) + (char nl) + 'CANON NOW')) 'one blank line separates the parts'
    assert equal (($both | split row '🪜' | length)) 2 'the Ladder appears exactly once'
}

core-suite
print 'design-guard core ok — intent classifier, length gate and body assembly hold'
