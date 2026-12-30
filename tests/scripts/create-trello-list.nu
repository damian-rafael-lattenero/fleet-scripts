# tests/scripts/create-trello-list.nu — the create-trello-list verb end to end
# without touching the network: the door advertises it, --help names its flags,
# and a malformed task line is refused (exit 1) before any API call.
#
# aliases: strict
# kind: unit
# kind: e2e
use std/assert
use ../../lib/log.nu [log-step]

export type HubPath = string
export type NuPath = string
export type ScriptPath = string
export type FilePath = string
export type Text = string
export type Run = record<exit_code: int, stdout: string, stderr: string>

const HUB: HubPath = '/Users/lattenero/Scripts'
const NU: NuPath = '/Users/lattenero/.local/bin/nu-nightly'
const SCRIPT: ScriptPath = '/Users/lattenero/Scripts/scripts/create-trello-list.nu'
const BAD: FilePath = '/tmp/trello-create-list-bad.txt'
const EMPTY: FilePath = '/tmp/trello-create-list-empty.txt'
const GOOD: FilePath = '/tmp/trello-create-list-good.txt'

# 1. the door advertises the verb
let door: Run = (do { ^$NU ($HUB | path join 'scripts' 'fleet.nu') list } | complete)
assert equal $door.exit_code 0 'fleet list must exit 0'
assert (($door.stdout | ansi strip) | str contains 'create-trello-list') 'fleet list must name create-trello-list'

# 2. --help names the flags
let help: Run = (do { ^$NU $SCRIPT --help } | complete)
assert equal $help.exit_code 0 'the help must exit 0'
assert (($help.stdout | ansi strip) | str contains '--workspace') 'the help must list --workspace'
assert (($help.stdout | ansi strip) | str contains '--dry-run') 'the help must list --dry-run'
assert (($help.stdout | ansi strip) | str contains '--create-board') 'the help must list --create-board'

# 3. a malformed line is refused before any API call (no credentials or network needed)
log-step 'writing the malformed fixture'
"Task |\n" | save -f $BAD
let run: Run = (do { ^$NU $SCRIPT $BAD } | complete)
assert equal $run.exit_code 1 'a malformed task line must exit 1'
assert (($run.stderr | str contains 'empty status') or ($run.stdout | str contains 'empty status')) 'the error must name the problem'
log-step 'removing the malformed fixture'
rm -f $BAD

# 4. a missing file is refused with a clear message
let missing: Run = (do { ^$NU $SCRIPT '/tmp/trello-create-list-no-such-file.txt' } | complete)
assert equal $missing.exit_code 1 'a missing task file must exit 1'
assert ($missing.stderr | str contains 'no such task file') 'the message must name the missing task file'

# 5. an empty task file is a clean no-op (exit 0, no network, no cards)
log-step 'writing the empty fixture'
'' | save -f $EMPTY
let blank: Run = (do { ^$NU $SCRIPT $EMPTY } | complete)
assert equal $blank.exit_code 0 'an empty task file must exit 0'
assert ($blank.stdout | str contains 'no tasks') 'an empty file is reported as no tasks'
log-step 'removing the empty fixture'
rm -f $EMPTY

# 6. --board together with --create-board is refused before any API call
let conflict: Run = (do { ^$NU $SCRIPT --board Foo --create-board Bar } | complete)
assert equal $conflict.exit_code 1 '--board with --create-board must exit 1'
assert ($conflict.stderr | str contains 'not both') 'the error must name the flag conflict'

# 7. --help names --guests, and a malformed --guests is refused before any API call
assert (($help.stdout | ansi strip) | str contains '--guests') 'the help must list --guests'
log-step 'writing the valid guest fixture'
"Tarea con invitado\n" | save -f $GOOD
let bad_guests: Run = (do { ^$NU $SCRIPT $GOOD --guests 'pintos.mariadelsol@gmail.com, no-mail' } | complete)
assert equal $bad_guests.exit_code 1 'an invalid --guests email must exit 1'
assert (($bad_guests.stderr | str contains 'no-mail') and ($bad_guests.stderr | str contains 'invalid --guests')) 'the error must name the invalid guest token'
log-step 'removing the valid guest fixture'
rm -f $GOOD

# 8. a malformed label field is refused before any API call
log-step 'writing the bad-label fixture'
"Tarea | labels: P2:chartreuse\n" | save -f $GOOD
let bad_lbl: Run = (do { ^$NU $SCRIPT $GOOD } | complete)
assert equal $bad_lbl.exit_code 1 'an invalid label color must exit 1'
assert ($bad_lbl.stderr | str contains 'chartreuse') 'the error must name the invalid label color'
log-step 'removing the bad-label fixture'
rm -f $GOOD

# 9. --admins and --promote-from are advertised; malformed --admins fails before any API call.
assert (($help.stdout | ansi strip) | str contains '--admins') 'the help must list --admins'
assert (($help.stdout | ansi strip) | str contains '--promote-from') 'the help must list --promote-from'
log-step 'writing the valid admin fixture'
"Tarea con administrador\n" | save -f $GOOD
let bad_admins: Run = (do { ^$NU $SCRIPT $GOOD --admins 'pintos.mariadelsol@gmail.com, no-mail' } | complete)
assert equal $bad_admins.exit_code 1 'an invalid --admins email must exit 1'
assert (($bad_admins.stderr | str contains 'no-mail') and ($bad_admins.stderr | str contains 'invalid --admins')) 'the error must name the invalid admin token'
log-step 'removing the valid admin fixture'
rm -f $GOOD

# 10. no task file is refused unless a promote source or a new board is given;
#     with --promote-from, invalid guests/admins still fail before any API call.
let no_file: Run = (do { ^$NU $SCRIPT } | complete)
assert equal $no_file.exit_code 1 'a run with no task file, no promote source and no new board must exit 1'
assert ($no_file.stderr | str contains 'pass the task file') 'the error must ask for the task file'

let no_file_bad_guest: Run = (do { ^$NU $SCRIPT --promote-from 'Martes 29' --guests 'no-mail' } | complete)
assert equal $no_file_bad_guest.exit_code 1 'invalid guests with no task file must exit 1'
assert ($no_file_bad_guest.stderr | str contains 'invalid --guests') 'the error must name the invalid guest token'

let no_file_bad_admin: Run = (do { ^$NU $SCRIPT --promote-from 'Martes 29' --admins 'no-mail' } | complete)
assert equal $no_file_bad_admin.exit_code 1 'invalid admins with no task file must exit 1'
assert ($no_file_bad_admin.stderr | str contains 'invalid --admins') 'the error must name the invalid admin token'

print 'scripts/create-trello-list ok — listing, help, malformed file, missing file, empty file, flag conflict, invalid guests, invalid labels, invalid admins, no-file promote guards'
