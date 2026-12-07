# test_deploy_stop.nu — the pure-core proofs for lib/deploy-stop.nu: the
# bootout verdict table, the per-label mode table, the plan/summary words and
# the fork's swap warning.
#
# aliases: strict
# kind: unit
use std/assert
use ../../lib/deploy-stop.nu *

# 1. the verdict table: a running 0 is «stopped», an idle 0 is «cleared»,
#    3 is not-loaded (the receipt DeploySpawn's bootout ladder reads), and
#    anything else keeps launchd's words behind FAILED.
assert equal (bootout-verdict 0 true "") "stopped"
assert equal (bootout-verdict 0 false "") "cleared (was idle)"
assert equal (bootout-verdict 3 true "") "was not loaded"
assert str contains (bootout-verdict 7 true "  Input/output error ") "FAILED exit 7: Input/output error"
assert equal (failed? "stopped") false
assert equal (failed? "FAILED exit 7: boom") true

# 2. the mode table: --dry-run plans everything; the default kill clears a
#    loaded label and skips an unloaded one (the owner's 3/12 law).
assert equal (action-mode-for false true) "plan"
assert equal (action-mode-for false false) "plan"
assert equal (action-mode-for true true) "kill"
assert equal (action-mode-for true false) "skip"
assert equal (plan-action true) "would bootout"
assert equal (plan-action false) "— not loaded"

# 3. the summary counts only what the force actually stopped.
assert equal (stop-summary 2 2) "stopped 2 of 2 running deploy jobs"
assert equal (stop-summary 0 0) "stopped 0 of 0 running deploy jobs"

# 4. the swap warning names the fork's arc ONLY while it runs; every other
#    job and every idle fork answers empty.
assert str contains (swap-warning "fork" "RUNNING") "/Applications/ZCode.app"
assert equal (swap-warning "fork" "idle") ""
assert equal (swap-warning "brain" "RUNNING") ""
print "test_deploy_stop ok"
