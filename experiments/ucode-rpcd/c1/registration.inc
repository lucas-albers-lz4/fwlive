rpc_failure() {
	local_status "$1" '{}' 251
	request "$reader" fwlive "$1" '{}'
	ucode -S -e 'import {stdin} from "fs";
		const r = json(stdin);
		assert(length(r.result) == 1 && r.result[0] === 5);' < "$work/reply"
}

ptr_ok() {
	request "$reader" fwlive resolve '{"addresses":["127.0.0.1"]}'
	ucode -S -e 'import {stdin} from "fs";
		const r = json(stdin).result;
		assert(r[0] === 0 && !r[1].error && match(r[1].names["127.0.0.1"], /^localhost([.]lan)?$/));' < "$work/reply"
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
	if [ "$part" = reader-rules ]; then
		ptr_ok
	else
		request "$reader" fwlive resolve '{}'
		check_body http resolve resolve_unavailable < "$work/reply"
	fi
	mv "$work/saved" "$path"
done
ptr_ok
echo 'PASS independent peer failures and repaired PTR'

# Sessions change on restart. Check absence only after a fresh login.
for part in abi-1 guard; do
	echo "CHECK $part direct refusal and cached schema"
	mv "$runtime/$part" "$work/saved"
	rc=0
	"$entry" list > "$work/list" || rc=$?
	[ "$rc" = 125 ]
	cmp "$work/refused-list" "$work/list"
	rc=0
	"$entry" call rules </dev/null > "$work/direct" || rc=$?
	[ "$rc" = 125 ]
	[ ! -s "$work/direct" ]
	schema
	echo "CHECK $part cached RPC failure"
	rpc_failure rules
	echo "CHECK $part restart without component"
	/etc/init.d/rpcd restart
	reader=$(login reader)
	echo "CHECK $part absent object"
	ubus list > "$work/objects"
	if grep -qx fwlive "$work/objects"; then exit 1; fi
	local_status rules '{}' 4
	http_error "$reader" rules '{}' -32000
	echo "CHECK $part restart after repair"
	mv "$work/saved" "$runtime/$part"
	/etc/init.d/rpcd restart
	reader=$(login reader)
	echo "CHECK $part repaired schema and Rules"
	schema
	request "$reader" fwlive rules '{}'
	[ "$(jsonfilter -i "$work/reply" -e '@.result[1].backend')" = nft ]
	echo "PASS missing $part before and after restart, repaired registration"
done
