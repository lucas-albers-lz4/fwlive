rpc_failure() {
	local_status "$1" '{}' 251
	request "$reader" fwlive "$1" '{}'
	ucode -S -e 'import {stdin} from "fs";
		const r = json(stdin);
		assert(length(r.result) == 1 && r.result[0] === 5);' < "$work/reply"
}

# A failed Rules RPC must never masquerade as a successful empty map.
for part in reader-rules peers-1 reader-resolve /usr/lib/ucode/resolv.so; do
	case "$part" in
		/*) path=$part ;;
		*) path=$runtime/$part ;;
	esac
	mv "$path" "$work/saved"
	case "$part" in
		reader-rules|peers-1)
			rpc_failure rules
			rc=0
			"$companion" call rules </dev/null > "$work/direct" || rc=$?
			[ "$rc" = 124 ]
			[ ! -s "$work/direct" ] ;;
		*)
			request "$reader" fwlive rules '{}'
			[ "$(jsonfilter -i "$work/reply" -e '@.result[1].backend')" = nft ] ;;
	esac
	request "$reader" fwlive resolve '{}'
	if [ "$part" = reader-rules ]; then
		check_body http resolve < "$work/reply"
	else
		check_body http resolve resolve_unavailable < "$work/reply"
	fi
	mv "$work/saved" "$path"
done
request "$reader" fwlive resolve '{}'
check_body http resolve < "$work/reply"
echo 'PASS independent peer failures and repaired PTR'

# Sessions change on restart. Check absence only after a fresh login.
for part in abi-1 guard; do
	mv "$runtime/$part" "$work/saved"
	rc=0
	"$entry" list > "$work/list" || rc=$?
	[ "$rc" = 125 ]
	[ ! -s "$work/list" ]
	schema
	rpc_failure rules
	/etc/init.d/rpcd restart
	reader=$(login reader)
	ubus list > "$work/objects"
	if grep -qx fwlive "$work/objects"; then exit 1; fi
	local_status rules '{}' 4
	http_error "$reader" rules '{}' -32000
	mv "$work/saved" "$runtime/$part"
	/etc/init.d/rpcd restart
	reader=$(login reader)
	schema
	request "$reader" fwlive rules '{}'
	[ "$(jsonfilter -i "$work/reply" -e '@.result[1].backend')" = nft ]
	echo "PASS missing $part before and after restart, repaired registration"
done
