mv "$runtime/poll-native-1" "$work/saved"
request "$app_only" fwlive poll '{}'
[ "$(jsonfilter -i "$work/reply" -e '@.result[1].error')" = poll_access_denied ]
request "$reader" fwlive poll '{}'
[ "$(jsonfilter -i "$work/reply" -e '@.result[1].error')" = poll_runtime_mismatch ]
mv "$work/saved" "$runtime/poll-native-1"
for worker in poll-owner.uc poll-filter-worker.uc guarded-reply.uc; do
	mv "$runtime/$worker" "$work/saved"
	request "$reader" fwlive poll '{}'
	[ "$(jsonfilter -i "$work/reply" -e '@.result[1].error')" = poll_runtime_unavailable ]
	mv "$work/saved" "$runtime/$worker"
done
echo 'PASS poll authorization before capability errors'
