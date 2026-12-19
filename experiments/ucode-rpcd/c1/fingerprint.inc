# Both markers exist. Test valid but unequal fingerprints, then equal
# malformed fingerprints so an equality-only check would fail the test.
cap=$runtime/poll-native-1
app_cap=$poll/poll-native-1
sha256sum "$cap" "$app_cap" >> "$work/installed"
for digit in 0 x; do
	printf '%064d\n' 0 | tr 0 "$digit" > "$work/wrong-cap"
	mount --bind "$work/wrong-cap" "$cap"
	[ "$(wc -c < "$cap")" = 65 ]
	grep -qxE "$digit{64}" "$cap"
	if [ "$digit" = x ]; then
		mount --bind "$work/wrong-cap" "$app_cap"
		cmp "$app_cap" "$cap"
	else
		grep -qxE '[a-f0-9]{64}' "$app_cap"
		if cmp -s "$app_cap" "$cap"; then exit 1; fi
	fi
	: > "$work/calls"
	request "$app_only" fwlive poll '{"addresses":["50"]}'
	check_body http poll poll_access_denied < "$work/reply"
	request "$reader" fwlive poll '{"addresses":["50"]}'
	check_body http poll poll_runtime_mismatch < "$work/reply"
	[ ! -s "$work/calls" ]
	call "$reader" rules '{}'
	[ "$(jsonfilter -i "$work/reply" -e '@.result[1].backend')" = nft ]
	call "$reader" resolve '{"addresses":["127.0.0.1"]}'
	ucode -S -e 'import {stdin} from "fs";
		const r = json(stdin).result[1];
		assert(!r.error && match(r.names["127.0.0.1"], /^localhost([.]lan)?$/));' < "$work/reply"
	if [ "$digit" = x ]; then umount "$app_cap"; fi
	umount "$cap"
	cmp "$app_cap" "$cap"
	call "$reader" poll '{"addresses":["50"]}'
	check_body http poll '' < "$work/reply"
done
echo 'PASS installed C1 mismatched and malformed fingerprints, independent peers and repaired Poll'
