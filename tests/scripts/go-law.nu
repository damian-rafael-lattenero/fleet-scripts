#!/opt/homebrew/bin/nu
# go-law test — the seven laws, allow cases, pragma exemptions, and the
# end-to-end stdin deny with its ledger row.
# kind: unit
# kind: e2e

use std/assert
use /Users/lattenero/Scripts/lib/log.nu log-step
use /Users/lattenero/Scripts/scripts/hooks/go-law.nu *

type FindingRow = record<rule: string, name: string, kind: string>
type FindingRows = list<FindingRow>
type Rule = string
type ToolInput = record<file_path: string, content: string>
type Payload = record<session_id: string, tool_input: ToolInput>
type ShellRun = record<exit_code: int, stdout: string, stderr: string>
type LogPath = string
type LogLines = list<string>

def by-rule [rows: FindingRows, rule: Rule]: nothing -> FindingRows {
    $rows | where rule == $rule
}

def main []: nothing -> nothing {
    # ── 1. ignored-error ──
    let f1: FindingRows = (findings-of 'package main
func f() {
    _ = build()
    x, _ := strconv.Atoi(s)
}')
    assert equal (by-rule $f1 'ignored-error' | length) 2 "a blank-assigned call denies in both forms"
    let ok1: FindingRows = (findings-of 'package main
func f() {
    x, err := build()
    if err != nil { return err }
    v, ok := x.(string)
    _, _ = v, ok
}')
    assert equal (by-rule $ok1 'ignored-error' | length) 0 "checked error + comma-ok pass"
    assert equal (by-rule $ok1 'type-assertion' | length) 0 "comma-ok assertion passes the type law"

    # ── 2. type-assertion ──
    let f2: FindingRows = (findings-of 'package main
func f() { x := v.(T) }')
    assert equal (by-rule $f2 'type-assertion' | length) 1 "a bare assertion denies"
    let ok2: FindingRows = (findings-of 'package main
func f() {
    x, ok := v.(T)
    _, _ = x, ok
    switch t := v.(type) {
    case string: _ = t
    default:
    }
}')
    assert equal (by-rule $ok2 'type-assertion' | length) 0 "comma-ok and type switch pass"

    # ── 3. panic-exit ──
    let f3: FindingRows = (findings-of 'package lib
func f() { panic("boom") }')
    assert equal (by-rule $f3 'panic-exit' | length) 1 "panic outside main denies"
    let f3main: FindingRows = (findings-of 'package main
func main() {
    panic("boom")
}')
    assert equal (by-rule $f3main 'panic-exit' | length) 0 "panic inside func main is allowed"
    let f3log: FindingRows = (findings-of 'package lib
func f() { log.Fatal(err) }')
    assert equal (by-rule $f3log 'panic-exit' | length) 1 "log.Fatal outside main denies"

    # ── 4. init-func ──
    let f4: FindingRows = (findings-of 'package main
func init() { setup() }')
    assert equal (by-rule $f4 'init-func' | length) 1 "func init denies"
    let ok4: FindingRows = (findings-of 'package main
func initialize() {}')
    assert equal (by-rule $ok4 'init-func' | length) 0 "a named initializer passes"

    # ── 5. sleep-loop ──
    let f5: FindingRows = (findings-of 'package main
func f() {
    time.Sleep(time.Second)
    for {
        if ready() { break }
    }
}')
    assert equal (by-rule $f5 'sleep-loop' | length) 2 "sleep and a busy for loop both deny"
    let ok5: FindingRows = (findings-of 'package main
func f(ctx context.Context) {
    for {
        select {
        case <-ctx.Done():
            return
        default:
        }
    }
    for i := 0; i < 3; i++ {}
    for range xs {}
}')
    assert equal (by-rule $ok5 'sleep-loop' | length) 0 "a select loop and bounded loops pass"

    # ── 6. bare-go ──
    let f6: FindingRows = (findings-of 'package main
func f() {
    go serve()
}')
    assert equal (by-rule $f6 'bare-go' | length) 1 "a goroutine with no join evidence denies"
    let ok6: FindingRows = (findings-of 'package main
func f() {
    var wg sync.WaitGroup
    go serve()
    wg.Wait()
}')
    assert equal (by-rule $ok6 'bare-go' | length) 0 "a goroutine joined by Wait passes"

    # ── 7. loose-string ──
    let f7: FindingRows = (findings-of 'package main
func f() {
    msg := "hello"
    use(msg)
}')
    assert equal (by-rule $f7 'loose-string' | length) 1 "a local string literal denies"
    let ok7: FindingRows = (findings-of 'package main
import "fmt"
const Name = "hello"
const (
    Greeting = "hi"
)
var ErrBad = errors.New("bad")
func f() {
    println("")
    _ = Name
    _ = Greeting
}')
    assert equal (by-rule $ok7 'loose-string' | length) 0 "imports, const/var homes, and empty strings pass"

    # ── pragma exemptions ──
    let ex: FindingRows = (findings-of '// go-law: exempt panic-exit,loose-string
package main
func f() { panic("boom") }')
    assert equal ($ex | length) 0 "the pragma exempts the named rules"
    let exAll: FindingRows = (findings-of '// go-law: exempt *
package main
func f() { _ = build() }')
    assert equal ($exAll | length) 0 "the wildcard pragma exempts every rule"

    # ── end-to-end: stdin deny, ledger row, test, markdown ──
    let payload: Payload = {
        session_id: 'go-law-test'
        tool_input: {
            file_path: '/tmp/Scratch.go'
            content: "package main\nfunc f() { _ = build() }\n"
        }
    }
    let log: LogPath = ('/tmp' | path join 'go-law-test.tsv')
    log-step 'go-law test: e2e deny case'
    ^rm -f $log
    log-step 'go-law test: invoke hook deny'
    let res: ShellRun = (do { $payload | to json -r | ^nu --stdin /Users/lattenero/Scripts/scripts/hooks/go-law.nu --log $log } | complete)
    assert equal $res.exit_code 2 "the deny exits 2"
    assert ($res.stderr | str contains 'ignored-error') "the stderr names the law"
    let rows: LogLines = (open --raw $log | lines)
    assert equal ($rows | length) 1 "exactly one ledger row"
    assert ($rows | first | str contains 'ignored-error') "the row names the rule"

    let testPayload: Payload = {
        session_id: 'go-law-test'
        tool_input: {
            file_path: '/tmp/Scratch_test.go'
            content: "package main\nfunc TestF(t *testing.T) { msg := \"hello\"; _ = msg }\n"
        }
    }
    log-step 'go-law test: test-source exemption case'
    let testRes: ShellRun = (do { $testPayload | to json -r | ^nu --stdin /Users/lattenero/Scripts/scripts/hooks/go-law.nu --log $log } | complete)
    assert equal $testRes.exit_code 0 "a test source is exempt from loose-string"

    let mdPayload: Payload = {
        session_id: 'go-law-test'
        tool_input: {
            file_path: '/tmp/notes.md'
            content: "not go\n"
        }
    }
    log-step 'go-law test: non-go file case'
    let mdRes: ShellRun = (do { $mdPayload | to json -r | ^nu --stdin /Users/lattenero/Scripts/scripts/hooks/go-law.nu --log $log } | complete)
    assert equal $mdRes.exit_code 0 "a non-Go path is ignored"

    print "go-law test: seven laws + exemptions + pragma + e2e green"
}
