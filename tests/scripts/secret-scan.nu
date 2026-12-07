# secret-scan.nu end to end on a fixture tree: the clean tree passes with the
# gate's exact receipt, a planted generic key fails with the rule and the file
# named and the VALUE redacted, and a non-directory argument is refused before
# any scan. The key is assembled at run time so this test file is never itself
# a finding.
# aliases: strict
# kind: e2e
use std/assert

type SelfPath = path
type ScriptPath = path
type FixtureRoot = path
type FilePath = path
type Text = string
type Run = record<exit_code: int, stdout: string, stderr: string>

const SELF: SelfPath = (path self)
const SCRIPT: ScriptPath = ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'secret-scan.nu')

def fire [target: Text]: nothing -> Run {
    do { ^$nu.current-exe $SCRIPT $target } | complete
}

let root: FixtureRoot = (mktemp -d -t 'secret-scan.XXXXXX')
let target: Text = ($root | path expand | into string)
"nothing sensitive: a plain README for the clean pass.\n" | save --force ($root | path join 'README.md')

let clean: Run = (fire $target)
assert equal ($clean.stderr | str trim) '' $"the clean pass must not error: ($clean.stderr)"
assert equal $clean.exit_code 0 'a clean tree exits 0'
assert equal ($clean.stdout | str trim) $"✓ no secrets in the working tree: ($target)"

# The planted credential: fragments joined at run time, never a literal in the
# repo (the pre-commit gate would rightly flag this very file).
let access: Text = ('AKIA' + 'ZZ4Q7XK2M3N5P7R9')
let secret: Text = ('Zx9Q2wEr' + '7Ty1Ui3Op5As8Df6Gh4Jk2Lm3Nb6Vc0X')
let leak: FilePath = ($root | path join 'leak.env')
($"aws_access_key_id = ($access)\naws_secret_access_key = ($secret)\n" | save --force $leak)
let planted: Run = (fire $target)
assert equal $planted.exit_code 1 'a finding exits 1, never 0'
assert ($planted.stderr | str contains 'generic-api-key') 'the rule is named'
assert ($planted.stderr | str contains 'leak.env') 'the file is named'
assert ($planted.stderr | str contains 'values redacted') 'the receipt says the value is redacted'
assert (not ($planted.stderr | str contains $secret)) 'the secret value itself never prints'
assert (not ($planted.stderr | str contains $access)) 'the access key value itself never prints'

let badPath: FilePath = ($root | path join 'README.md')
let badTarget: Text = ($badPath | path expand | into string)
let bad: Run = (fire $badTarget)
assert equal $bad.exit_code 1 'a file argument is refused'
assert equal ($bad.stderr | str trim) $"✗ not a directory: ($badTarget)"
rm -r -f $root
print 'scripts/secret-scan ok — clean receipt, redacted finding with exit 1, non-directory refusal'
