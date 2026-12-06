# nu-law strict source — a partial Edit must be judged against the whole
# prospective file: pre-existing debt cannot be smuggled past by editing an
# unrelated line, and the strict marker cannot be removed by an Edit.
# covers: /Users/lattenero/Scripts/scripts/hooks/nu-law.nu
# kind: e2e
use std/assert

type EditInput = record<file_path: string, old_string: string, new_string: string, replace_all: bool>
type Payload = record<tool_name: string, session_id: string, tool_input: EditInput>
type Fired = record<exit_code: int, stdout: string, stderr: string>

const HOOK: string = '/Users/lattenero/.zcode/hooks/nu-law.nu'
const LOG: string = '/tmp/nu-law-strict-test.tsv'

def strict-header []: nothing -> string {
    '# aliases: ' + 'strict'
}

def fire-edit [file: string, old: string, new: string]: nothing -> Fired {
    let payload: Payload = {
        tool_name: 'Edit'
        session_id: 'nu-law-strict-test'
        tool_input: {file_path: $file, old_string: $old, new_string: $new, replace_all: false}
    }
    let answer: Fired = (do {
        with-env {ZCODE_TRACE: '0'} {
            $payload | to json -r | ^$nu.current-exe --stdin $HOOK --log $LOG
        } | complete
    })
    {exit_code: $answer.exit_code, stdout: $answer.stdout, stderr: $answer.stderr}
}

def main []: nothing -> nothing {
    let strict: string = '/tmp/nu-law-strict-source.nu'
    let clean: string = '/tmp/nu-law-strict-clean.nu'

    ([(strict-header) 'let value: any = read' 'print $value'] | str join (char nl)) | save -f $strict
    ([(strict-header) 'type Name = string' 'let n: Name = "x"' 'print $n'] | str join (char nl)) | save -f $clean

    let hidden: Fired = (fire-edit $strict 'print $value' 'print 2')
    assert equal $hidden.exit_code 2 'pre-existing any is caught through a harmless edit'
    assert ($hidden.stderr | str contains 'No weak types') 'the whole-file deny names the weak type'

    let removed: Fired = (fire-edit $strict (strict-header) '# aliases: loose')
    assert equal $removed.exit_code 2 'removing the strict marker is denied'
    assert ($removed.stderr | str contains 'marker is a contract') 'the marker deny explains the contract'

    let allowed: Fired = (fire-edit $clean 'print $n' 'print $n')
    assert equal $allowed.exit_code 0 'a clean strict edit passes'

    let multi: string = '/tmp/nu-law-strict-multiline.nu'
    ([(strict-header) 'def bad [' '  x: string' ']: nothing -> any {' '  $x' '}' 'print 1'] | str join (char nl)) | save -f $multi
    let multiline: Fired = (fire-edit $multi 'print 1' 'print 2')
    assert equal $multiline.exit_code 2 'a multiline return type is checked as one signature'
    assert ($multiline.stderr | str contains 'No weak types') 'the multiline weak return is named'

    # A multiline signature separates its parameters by newline: each one is
    # still one annotation (measured 6/12 — the header flattening collapsed
    # them into a single raw type and denied a clean strict file).
    let queued: string = '/tmp/nu-law-strict-multiline-clean.nu'
    ([
        (strict-header)
        'type Name = string'
        'type Count = int'
        'def pair ['
        '  a: Name'
        '  b: Count'
        ']: nothing -> Count {'
        '  $b'
        '}'
        'print 1'
    ] | str join (char nl)) | save -f $queued
    let cleanMulti: Fired = (fire-edit $queued 'print 1' 'print 2')
    assert equal $cleanMulti.exit_code 0 'aliased params on separate lines pass'

    let rawMulti: string = '/tmp/nu-law-strict-multiline-raw.nu'
    ([(strict-header) 'def bad [' '  x: string' ']: nothing -> nothing {' '  $x' '}' 'print 1'] | str join (char nl)) | save -f $rawMulti
    let rawParam: Fired = (fire-edit $rawMulti 'print 1' 'print 2')
    assert equal $rawParam.exit_code 2 'a raw scalar on its own line is still denied'
    assert ($rawParam.stderr | str contains 'raw type annotations') 'the deny names the raw annotation'

    rm -rf $strict $clean $multi $queued $rawMulti
    print 'nu-law strict source ok — whole-file debt, marker removal, multiline and clean edits hold'
}
