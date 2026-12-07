# tests/lib/docker-event.nu — the two status predicates behind the health
# wait. Exact matching is the law: "health_status: unhealthy" CONTAINS
# "healthy", and a substring check once passed a sick container.
#
# aliases: strict
# kind: unit
use std/assert
use ../../lib/docker-event.nu *

assert (healthy? 'healthy')
assert (healthy? " healthy\n")
assert (not (healthy? 'starting'))
assert (not (healthy? 'unhealthy'))
assert (not (healthy? ''))

assert (healthy-event? 'health_status: healthy')
assert (healthy-event? "health_status: healthy\n")
assert (not (healthy-event? 'health_status: unhealthy'))
assert (not (healthy-event? 'health_status: starting'))

print 'docker-event ok — exact healthy matching holds'
