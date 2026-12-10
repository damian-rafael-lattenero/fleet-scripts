# restart-zcode-units.nu — the verb's pure census: the padded `ps` parse, the
# ZCode predicate (main, bundle path, CLI comms) and the filter. Nothing here
# spawns a process or reads the live machine; the read-only e2e leg lives in
# restart-zcode.nu beside this file.
# covers: /Users/lattenero/Scripts/scripts/restart-zcode.nu
# kind: unit
use std/assert
use ../../scripts/restart-zcode.nu [parse-procs is-zcode zcode-procs]

type PsText = string
type Comm = string
type CommList = list<Comm>
type Pid = int
type PidList = list<Pid>
type ProcRow = record<pid: int, comm: string>
type ProcRows = list<ProcRow>

# The padding trap (measured 1/12): `ps -axo pid=,comm=` right-pads the pid,
# and a whitespace-blind parse put the padding inside comm and lost the pid.
let padded: PsText = "  6245 ZCode\n 6260 /Applications/ZCode.app/Contents/Frameworks/ZCode Helper.app/Contents/MacOS/ZCode Helper\n 9583 /Applications/ZCode.app/Contents/Resources/tools/ripgrep/rg\n  700 zcode-cli\n  701 zcode-node-repl-mcp\n  800 Ghostty\n  801 java\n"
let rows: ProcRows = (parse-procs $padded)
let allPids: PidList = [6245 6260 9583 700 701 800 801]
let victimPids: PidList = [6245 6260 9583 700 701]
assert equal ($rows | length) 7 'every non-empty line is one row'
assert equal ($rows | get pid) $allPids 'the padded pids parse whole'
assert equal ($rows | first | get comm) 'ZCode' 'the main comm is exact'
assert equal ($rows | last | get comm) 'java' 'a foreign process keeps its comm'

# Blank and headless lines are noise, never rows.
let noisy: PsText = "\n   \nnot a pid line\n  42 ZCode\n"
let noisyPids: PidList = [42]
assert equal (parse-procs $noisy | get pid) $noisyPids 'only a pid+comm line becomes a row'

# The predicate: the main, the bundle executables (helpers, bundled rg) and
# the bare CLI runners are ZCode's; everything else is not.
let yes: CommList = ["ZCode" "/Applications/ZCode.app/Contents/Frameworks/ZCode Helper.app/Contents/MacOS/ZCode Helper" "/Applications/ZCode.app/Contents/Resources/tools/ripgrep/rg" "zcode-cli" "zcode-node-repl-mcp"]
let no: CommList = ["Ghostty" "java" "zcode-bot" "ZCode Helper" "/Applications/Other.app/ZCode" "zcode-cli-helper" "/Applications/ZCode.app"]
for comm in $yes {
    assert (is-zcode $comm) $"($comm) belongs to ZCode"
}
for comm in $no {
    assert (not (is-zcode $comm)) $"($comm) is not a ZCode process"
}

# The filter keeps the victims in `ps` order (main first is not required —
# the kill pass hits every pid regardless).
let victims: ProcRows = (zcode-procs $rows)
assert equal ($victims | get pid) $victimPids 'the three bundle processes and the two CLIs'
assert equal ($victims | length) 5 'Ghostty and java never enter the kill list'

print 'scripts/restart-zcode units ok — parse, predicate, filter'
