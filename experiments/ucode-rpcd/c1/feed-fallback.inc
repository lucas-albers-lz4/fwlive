# The standalone boot already traced the stock companion. Label only
# the guarded companion in the separate boot with the optional runtime.
if [ "$mode" = optional ]; then
	guarded=/usr/libexec/fwlive-poll/fwlive.sh
	cap=/usr/libexec/fwlive-poll-runtime/poll-native-1
	resolver=/usr/lib/ucode/resolv.so
	sha256sum "$guarded" "$cap" "$resolver" >> "$work/installed"
	awk -v trace="$work/calls" '
		{ print }
		$0 == "fetch_firewall_logs() {" { print "echo guarded-poll >> " trace }
		$0 == "resolve_addresses() {" { print "echo guarded-resolve >> " trace }
	' "$guarded" > "$work/guarded"
	sh -n "$work/guarded"
	chmod 0700 "$work/guarded"
	mount --bind "$work/guarded" "$guarded"

	check_event() {
		ucode -S -e 'import {stdin} from "fs";
			const r = json(stdin).result;
			assert(r[0] === 0 && !r[1].error && type(r[1].log) == "array");
			assert(length(filter(r[1].log, row => index(row.msg, "SIX_NATIVE: DROP IN=wan") >= 0)));' < "$work/reply"
	}
	check_ptr() {
		ucode -S -e 'import {stdin} from "fs";
			const r = json(stdin).result;
			assert(r[0] === 0 && !r[1].error && match(r[1].names["127.0.0.1"], /^localhost([.]lan)?$/));' < "$work/reply"
	}
	printf '%064d\n' 0 > "$work/wrong-cap"
	mount --bind "$work/wrong-cap" "$cap"
	[ "$(wc -c < "$cap")" = 65 ]
	grep -qxE '0{64}' "$cap"
	grep -qxE '[a-f0-9]{64}' /usr/libexec/fwlive-poll/poll-native-1
	if cmp -s "$cap" /usr/libexec/fwlive-poll/poll-native-1; then exit 1; fi
	: > "$work/calls"
	request "$app_only" fwlive poll '{"addresses":["50"]}'
	ucode -S -e 'import {stdin} from "fs";
		const r = json(stdin).result;
		assert(r[0] === 0 && r[1].error === "poll_access_denied" && type(r[1].log) == "array" && !length(r[1].log));' < "$work/reply"
	[ ! -s "$work/calls" ]
	request "$reader" fwlive poll '{"addresses":["50"]}'
	[ "$(cat "$work/calls")" = guarded-poll ]
	check_event
	call "$reader" rules '{}'
	[ "$(jsonfilter -i "$work/reply" -e '@.result[1].backend')" = nft ]
	call "$reader" resolve '{"addresses":["127.0.0.1"]}'
	check_ptr
	umount "$cap"
	call "$reader" poll '{"addresses":["50"]}'
	check_event
	echo 'PASS public mismatched fingerprint selected guarded shell Poll and repaired native Poll'

	mv "$resolver" "$work/saved-resolver"
	if ucode -S -e 'require("resolv");' 2>/dev/null; then exit 1; fi
	: > "$work/calls"
	request "$reader" fwlive resolve '{"addresses":["127.0.0.1"]}'
	[ "$(cat "$work/calls")" = guarded-resolve ]
	check_ptr
	call "$reader" poll '{"addresses":["50"]}'
	check_event
	call "$reader" rules '{}'
	[ "$(jsonfilter -i "$work/reply" -e '@.result[1].backend')" = nft ]
	mv "$work/saved-resolver" "$resolver"
	call "$reader" resolve '{"addresses":["127.0.0.1"]}'
	check_ptr
	umount "$guarded"
	echo 'PASS public missing resolver selected guarded shell PTR and repaired native PTR'
fi
