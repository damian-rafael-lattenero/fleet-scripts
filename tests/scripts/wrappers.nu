# wrappers.nu — the four thin deploy wrappers (deploy-bot, deploy-brain,
# deploy-fork, deploy-whatsapp) carry no logic by design; their ONE invariant
# is structural: the canonical script and the nu binary they invoke must
# EXIST. A moved canonical script must fail the gate, not a deploy.
# covers: /Users/lattenero/Scripts/scripts/deploy-bot.nu
# covers: /Users/lattenero/Scripts/scripts/deploy-brain.nu
# covers: /Users/lattenero/Scripts/scripts/deploy-fork.nu
# covers: /Users/lattenero/Scripts/scripts/deploy-whatsapp.nu
# kind: e2e
use std/assert

type SelfPath = path
type RootPath = path
type SourceText = string
type ScriptPath = string
type ScriptPaths = list<ScriptPath>
type NameText = string

const SELF: SelfPath = (path self)
let ROOT: RootPath = ($SELF | path expand | path dirname | path dirname | path dirname)

def script-refs [src: SourceText]: nothing -> ScriptPaths {
    $src | parse -r 'const \w+_SCRIPT: [\w<>]+ = "(?<p>[^"]+)"' | get p
}

def nu-refs [src: SourceText]: nothing -> ScriptPaths {
    $src | parse -r 'const NU: [\w<>]+ = "(?<p>[^"]+)"' | get p
}

# The explicit four (an orchestrator like deploy-all.nu shares the deploy-
# prefix but is NOT a thin wrapper — it must never ride this gate).
let wrappers: ScriptPaths = [
    ($ROOT | path join "scripts" "deploy-bot.nu" | into string)
    ($ROOT | path join "scripts" "deploy-brain.nu" | into string)
    ($ROOT | path join "scripts" "deploy-fork.nu" | into string)
    ($ROOT | path join "scripts" "deploy-whatsapp.nu" | into string)
]
assert equal ($wrappers | length) 4 "the four wrappers are all present"
assert ($wrappers | all {|w| $w | path exists}) "every wrapper file exists"

for w in $wrappers {
    let name: NameText = ($w | path basename)
    let src: SourceText = (open --raw $w)
    let scripts: ScriptPaths = (script-refs $src)
    assert equal ($scripts | length) 1 $"($name): exactly one canonical script const"
    for s in $scripts {
        assert equal ($s | path exists) true $"($name): canonical script missing — ($s)"
    }
    let nus: ScriptPaths = (nu-refs $src)
    assert equal ($nus | length) 1 $"($name): exactly one nu binary const"
    for n in $nus {
        assert equal ($n | path exists) true $"($name): nu binary missing — ($n)"
    }
}

print "test_deploy_wrappers ok"
