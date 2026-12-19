mv "$runtime/poll-native-1" "$work/saved"
request "$reader" fwlive poll '{}'
[ "$(jsonfilter -i "$work/reply" -e '@.result[1].error')" = poll_runtime_mismatch ]
mv "$work/saved" "$runtime/poll-native-1"
mv "$runtime/reader-resolve" "$work/saved"
request "$reader" fwlive resolve '{}'
[ "$(jsonfilter -i "$work/reply" -e '@.result[1].error')" = resolve_unavailable ]
mv "$work/saved" "$runtime/reader-resolve"
echo PASS-negative
for worker in poll-owner.uc poll-filter-worker.uc guarded-reply.uc; do
	mv "$runtime/$worker" "$work/saved"
	request "$reader" fwlive poll '{}'
	[ "$(jsonfilter -i "$work/reply" -e '@.result[1].error')" = poll_runtime_unavailable ]
	mv "$work/saved" "$runtime/$worker"
done
mv "$runtime/reader-rules" "$work/saved"
rc=0
"$poll/fwlive.sh" call rules </dev/null || rc=$?
[ "$rc" = 124 ]
mv "$work/saved" "$runtime/reader-rules"
echo PASS-unavailable
