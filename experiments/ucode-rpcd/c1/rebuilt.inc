# Same package version as the archived pair, different discovery contract.
printf '{}\n' > "$work/refused-list"
printf '%s  %s\n' 7da23cebec7e5f4d03f97e9dcbf7631a7eba84083d5a8beaaf91f0e114c96b8f /usr/libexec/rpcd/fwlive | sha256sum -c -
