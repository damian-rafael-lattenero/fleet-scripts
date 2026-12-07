# deploy-wrappers-units.nu — the three thin wrappers' ONE unit invariant: the
# product → canonical script mapping. The structural e2e (wrappers.nu) proves
# the paths exist; this test proves each wrapper points at ITS OWN repo — the
# copy-paste drift three near-identical files invite.
# covers: /Users/lattenero/Scripts/scripts/deploy-bot.nu
# covers: /Users/lattenero/Scripts/scripts/deploy-brain.nu
# covers: /Users/lattenero/Scripts/scripts/deploy-whatsapp.nu
# kind: unit
use std/assert

type SelfPath = path
type ScriptPath = string
type RepoName = string
type ScriptName = string
type BinName = string

const SELF: SelfPath = (path self)

# Each wrapper is sourced in its own block scope: the constants cannot collide
# and the wrapper's main is never the test's entry point.
do {
    source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'deploy-bot.nu')
    let script: ScriptPath = $BOT_SCRIPT
    let repo: RepoName = ($script | path dirname | path dirname | path basename)
    let name: ScriptName = ($script | path basename)
    let bin: BinName = ($NU | path basename)
    assert equal $repo 'zcode-bot-kotlin' 'the mirror bot runs zcode-bot-kotlin, never the WhatsApp bot'
    assert equal $name 'deploy-daemon.nu'
    assert equal $bin 'nu-nightly' 'the nightly binary builds the bot'
}

do {
    source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'deploy-brain.nu')
    let script: ScriptPath = $BRAIN_SCRIPT
    let repo: RepoName = ($script | path dirname | path dirname | path basename)
    let name: ScriptName = ($script | path basename)
    let bin: BinName = ($NU | path basename)
    assert equal $repo 'agent-brain'
    assert equal $name 'deploy-brain.nu'
    assert equal $bin 'nu'
}

do {
    source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'deploy-whatsapp.nu')
    let script: ScriptPath = $WHATSAPP_SCRIPT
    let repo: RepoName = ($script | path dirname | path dirname | path basename)
    let name: ScriptName = ($script | path basename)
    let bin: BinName = ($NU | path basename)
    assert equal $repo 'whatsdigest-kt' 'the WhatsApp bot runs whatsdigest-kt, never the mirror bot'
    assert equal $name 'deploy-daemon.nu'
    assert equal $bin 'nu-nightly'
}

print 'scripts/deploy-wrappers ok — each wrapper points at its own repo script'
