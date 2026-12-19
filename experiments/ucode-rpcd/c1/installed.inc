poll=/usr/libexec/fwlive-poll
runtime=/usr/libexec/fwlive-poll-runtime
# The pinned 1-r6 pair still refuses discovery without writing a reply.
: > "$work/refused-list"
absent fwlive-poll-runtime
[ ! -e "$poll/fwlive-stock.sh" ]
[ ! -e /usr/libexec/fwlive-log-filter.sh ]
# Check the installed paths before any instrumentation or failure injection.
ucode -S -e '
import { lstat } from "fs";
const poll = "/usr/libexec/fwlive-poll/";
const lib = "/usr/libexec/fwlive-poll-runtime/";
for (let path in ["/usr/libexec/rpcd/fwlive", poll + "fwlive.sh", poll + "wan.sh", lib + "guard"])
	assert(lstat(path).type == "file" && lstat(path).mode == 0700);
for (let path in [poll + "admission.uc", poll + "policy.uc", lib + "hot.uc", lib + "abi-1"])
	assert(lstat(path).type == "file" && lstat(path).mode == 0600);
'
echo 'PASS installed C1 paths and modes'
