# nu-law strict source — a partial Edit must be judged against the whole
# prospective file: pre-existing debt cannot be smuggled past by editing an
# unrelated line. Every file is strict by default; `# aliases: loose` is the
# explicit legacy opt-out.
# covers: /Users/lattenero/Scripts/scripts/hooks/nu-law.nu
# kind: e2e
use std/assert
use ../../lib/log.nu [log-step]

type FixturePath = string
type BodyText = string
type LogPath = string
type EditInput = record<file_path: string, old_string: string, new_string: string, replace_all: bool>
type Payload = record<tool_name: string, session_id: string, tool_input: EditInput>
type Fired = record<exit_code: int, stdout: string, stderr: string>

const HOOK: FixturePath = '/Users/lattenero/.zcode/hooks/nu-law.nu'
const LOG: LogPath = '/tmp/nu-law-strict-test.tsv'

def strict-header []: nothing -> BodyText {
    '# aliases: ' + 'strict'
}

def fire-edit [file: FixturePath, old: BodyText, new: BodyText]: nothing -> Fired {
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
    let strict: FixturePath = '/tmp/nu-law-strict-source.nu'
    let clean: FixturePath = '/tmp/nu-law-strict-clean.nu'
    let multi: FixturePath = '/tmp/nu-law-strict-multiline.nu'
    let queued: FixturePath = '/tmp/nu-law-strict-multiline-clean.nu'
    let rawMulti: FixturePath = '/tmp/nu-law-strict-multiline-raw.nu'
    let legacy: FixturePath = '/tmp/nu-law-default-strict.nu'
    let loose: FixturePath = '/tmp/nu-law-loose.nu'

    ([(strict-header) 'let value: any = read' 'print $value'] | str join (char nl)) | save -f $strict
    ([(strict-header) 'type Name = string' 'let n: Name = "x"' 'print $n'] | str join (char nl)) | save -f $clean

    let hidden: Fired = (fire-edit $strict 'print $value' 'print 2')
    assert equal $hidden.exit_code 2 'pre-existing any is caught through a harmless edit'
    assert ($hidden.stderr | str contains 'No weak types') 'the whole-file deny names the weak type'

    # Removing the now-redundant explicit marker cannot downgrade the file:
    # default strict keeps the same judgment, and the debt still denies.
    let removed: Fired = (fire-edit $strict (strict-header) '# aliases: loose')
    assert equal $removed.exit_code 2 'the loose opt-out cannot hide pre-existing weak types'
    assert ($removed.stderr | str contains 'No weak types') 'the deny is the debt, not the marker'

    let allowed: Fired = (fire-edit $clean 'print $n' 'print $n')
    assert equal $allowed.exit_code 0 'a clean strict edit passes'

    ([(strict-header) 'def bad [' '  x: string' ']: nothing -> any {' '  $x' '}' 'print 1'] | str join (char nl)) | save -f $multi
    let multiline: Fired = (fire-edit $multi 'print 1' 'print 2')
    assert equal $multiline.exit_code 2 'a multiline return type is checked as one signature'
    assert ($multiline.stderr | str contains 'No weak types') 'the multiline weak return is named'

    # A multiline signature separates its parameters by newline: each one is
    # still one annotation (measured 6/12 — the header flattening collapsed
    # them into a single raw type and denied a clean strict file).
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

    ([(strict-header) 'def bad [' '  x: string' ']: nothing -> nothing {' '  $x' '}' 'print 1'] | str join (char nl)) | save -f $rawMulti
    let rawParam: Fired = (fire-edit $rawMulti 'print 1' 'print 2')
    assert equal $rawParam.exit_code 2 'a raw scalar on its own line is still denied'
    assert ($rawParam.stderr | str contains 'raw type annotations') 'the deny names the raw annotation'

    # Default strict: no marker at all, raw scalar → denied.
    (['let n: string = "x"' 'print $n'] | str join (char nl)) | save -f $legacy
    let defaultDenied: Fired = (fire-edit $legacy 'print $n' 'print $n')
    assert equal $defaultDenied.exit_code 2 'an unmarked file is strict by default'
    assert ($defaultDenied.stderr | str contains 'raw type annotations') 'the default deny names the raw annotation'

    # The explicit opt-out: the same file with `# aliases: loose` passes
    # (record/any rules would still apply, but there are none here).
    (['# aliases: loose' 'let n: string = "x"' 'print $n'] | str join (char nl)) | save -f $loose
    let looseAllowed: Fired = (fire-edit $loose 'print $n' 'print $n')
    assert equal $looseAllowed.exit_code 0 'the explicit loose opt-out allows legacy scalar debt'

    # The measured escape failure: a literal backslash sent as one JSON
    # escape reaches the hook as a line break where the file holds
    # backslash + n. The denial must teach the cause, not only count.
    log-step 'nu-law strict e2e: planting the escape fixture'
    let escaped: FixturePath = '/tmp/nu-law-strict-escape.nu'
    ([(strict-header) 'type Body = string' 'let note: Body = "\n"' 'print $note'] | str join (char nl)) | save -f $escaped
    let brokenOld: BodyText = "let note: Body = \"\n\""
    let escapeDenied: Fired = (fire-edit $escaped $brokenOld 'print 2')
    assert equal $escapeDenied.exit_code 2 'the escape mismatch still denies'
    assert ($escapeDenied.stderr | str contains 'old_string matches 0 times') 'the deny counts the matches'
    assert ($escapeDenied.stderr | str contains 'backslash + n') 'the deny names the file side'
    assert ($escapeDenied.stderr | str contains 'a line break there') 'the deny names the edit side'
    assert ($escapeDenied.stderr | str contains 'two characters (\\)') 'the deny states the fix'
    assert ($escapeDenied.stderr | str contains 'diverges at character 18 of 20') 'the deny locates the divergence'

    rm -rf $strict $clean $multi $queued $rawMulti $legacy $loose $escaped
    print 'nu-law strict source ok — whole-file debt, default strict, explicit loose, multiline and clean edits hold'
}
