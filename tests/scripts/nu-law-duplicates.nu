# nu-law duplicate aliases — a second `type Name` in one file silently shadows
# the first and the file loses a shape. The gate denies it and names both
# lines; a single declaration and a commented one stay legal.
# covers: /Users/lattenero/Scripts/scripts/hooks/nu-law.nu
# kind: e2e
use std/assert

type FixturePath = string
type BodyText = string
type LogPath = string
type EditInput = record<file_path: string, old_string: string, new_string: string, replace_all: bool>
type Payload = record<tool_name: string, session_id: string, tool_input: EditInput>
type Fired = record<exit_code: int, stdout: string, stderr: string>

const HOOK: FixturePath = '/Users/lattenero/.zcode/hooks/nu-law.nu'
const LOG: LogPath = '/tmp/nu-law-duplicates-test.tsv'

def fire-edit [file: FixturePath, old: BodyText, new: BodyText]: nothing -> Fired {
    let payload: Payload = {
        tool_name: 'Edit'
        session_id: 'nu-law-duplicates-test'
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
    let dup: FixturePath = '/tmp/nu-law-dup.nu'
    let one: FixturePath = '/tmp/nu-law-one.nu'
    let commented: FixturePath = '/tmp/nu-law-commented-dup.nu'

    (['type Same = string' 'type Same = string' 'let a: Same = "x"' 'print $a'] | str join (char nl)) | save -f $dup
    let denied: Fired = (fire-edit $dup 'print $a' 'print $a')
    assert equal $denied.exit_code 2 'a duplicate alias denies the edit'
    assert ($denied.stderr | str contains 'Duplicate type alias') 'the deny names the law'
    assert ($denied.stderr | str contains 'Same') 'the deny names the alias'

    (['type Only = string' 'let a: Only = "x"' 'print $a'] | str join (char nl)) | save -f $one
    let allowed: Fired = (fire-edit $one 'print $a' 'print $a')
    assert equal $allowed.exit_code 0 'one declaration passes'

    (['type Kept = string' '# type Kept = int' 'let a: Kept = "x"' 'print $a'] | str join (char nl)) | save -f $commented
    let commentOk: Fired = (fire-edit $commented 'print $a' 'print $a')
    assert equal $commentOk.exit_code 0 'a commented duplicate is prose, not a declaration'

    rm -rf $dup $one $commented
    print 'nu-law duplicate aliases ok — one name one declaration; comments stay legal'
}
