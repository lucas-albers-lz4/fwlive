poll=/usr/libexec/fwlive-poll
runtime=/usr/libexec/fwlive-poll-runtime
printf '{}\n' > "$work/refused-list"
cp fwlive /usr/libexec/rpcd/fwlive
# This lab overlays the archived 1-r5 guard, which still executes .sh.
# The current launcher checks .uc. Only this fixture needs both names.
cp entry.uc "$poll/fwlive.sh"
ln -s fwlive.sh "$poll/fwlive.uc"
cp dispatcher.uc "$poll/"
chmod 600 "$poll/dispatcher.uc"
cp admission.uc policy.uc wan.sh "$poll/"
cp hot.uc "$runtime/"
chmod 700 "$poll/fwlive.sh" "$poll/wan.sh" /usr/libexec/rpcd/fwlive
rm "$poll/fwlive-stock.sh"
