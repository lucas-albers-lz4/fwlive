# A missing executable or broken import must leave unrelated RPC usable.
for part in fwlive.sh dispatcher.uc policy.uc; do
	mv "$poll/$part" "$work/saved"
	if [ "$part" = policy.uc ]; then printf 'invalid syntax!\n' > "$poll/$part"; fi
	schema
	rpc_failure rules
	# Missing dispatcher on the cached call, empty module at discovery.
	if [ "$part" = dispatcher.uc ]; then : > "$poll/$part"; fi
	/etc/init.d/rpcd restart
	reader=$(login reader)
	ubus list > "$work/objects"
	if grep -qx fwlive "$work/objects"; then exit 1; fi
	local_status rules '{}' 4
	http_error "$reader" rules '{}' -32000
	mv "$work/saved" "$poll/$part"
	/etc/init.d/rpcd restart
	reader=$(login reader)
	schema
	request "$reader" fwlive rules '{}'
	[ "$(jsonfilter -i "$work/reply" -e '@.result[1].backend')" = nft ]
	echo "PASS discovery refusal, login and repair for $part"
done
