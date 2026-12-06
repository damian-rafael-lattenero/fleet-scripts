# lib/session-memory.nu — the pure half of the SessionStart memory hook:
# classify the brain CLI's answer, parse its rows once, and render the one
# honest line per state. The hook keeps the shell call and the trace.
#
# aliases: strict
# purity: strict

export type Code = int
export type Description = string
export type AnswerState = string
export type MemoryKind = string
export type ContentText = string
export type MemoryRow = record<kind: MemoryKind, content: ContentText>
export type MemoryRows = list<MemoryRow>
export type MemoryLine = string
export type MemoryLines = list<MemoryLine>
export type MemoryText = string

# boundary: the brain CLI's stdout is untrusted JSON; the shape is checked and every row is parsed into MemoryRow with defaults.
export type BrainAnswer = any

# The answer's state, classified once: broken > garbage > empty > rows.
# The shape check is the honesty — `from json` is lenient, so a non-JSON body
# answers the string itself (measured 24/11).
# pure
export def answer-state [exit_code: Code, parsed: BrainAnswer]: nothing -> AnswerState {
  if $exit_code != 0 { return 'broken' }
  let d: Description = ($parsed | describe)
  if (($d == 'nothing') or (not (($d starts-with 'list') or ($d starts-with 'table')))) { return 'garbage' }
  if ($parsed | is-empty) { return 'empty' }
  'rows'
}

# The typed rows behind a list-shaped answer; any other shape answers none.
# pure
export def parse-rows [parsed: BrainAnswer]: nothing -> MemoryRows {
  let d: Description = ($parsed | describe)
  if not (($d starts-with 'list') or ($d starts-with 'table')) { return [] }
  $parsed | each {|m|
    {kind: (($m | get -o kind | default 'unknown') | into string), content: (($m | get -o content | default '') | into string)}
  }
}

# The one honest line per state — or the rows, one memory per line.
# pure
export def render-memory [state: AnswerState, rows: MemoryRows]: nothing -> MemoryText {
  match $state {
    'broken' => ('brain degraded (CLI non-zero exit): recent memory unavailable this session.')
    'garbage' => ('brain degraded (unparseable answer): recent memory unavailable this session.')
    'empty' => ('brain has no recent memories.')
    _ => { $rows | each {|m| $"- [($m.kind)] ($m.content)" } | str join (char newline) }
  }
}
