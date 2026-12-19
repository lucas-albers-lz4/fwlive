poll=/usr/libexec/fwlive-poll
runtime=/usr/libexec/fwlive-poll-runtime
printf '{}\n' > "$work/refused-list"
cp fwlive /usr/libexec/rpcd/fwlive
cp dispatcher.uc "$poll/fwlive.sh"
cp admission.uc policy.uc wan.sh "$poll/"
cp hot.uc "$runtime/"
chmod 700 "$poll/fwlive.sh" "$poll/wan.sh" /usr/libexec/rpcd/fwlive
rm "$poll/fwlive-stock.sh"
