	# This runs inside login's command substitution. Reserve stdout for the SID.
	if ! ubus -t 3 wait_for session >/dev/null 2>&1; then
		echo 'FAIL session registration unavailable within 3 seconds' >&2
		return 1
	fi
	login_failure() {
		registered=no
		if ubus -t 1 wait_for session >/dev/null 2>&1; then registered=yes; fi
		printf 'CHECK HTTP login attempt %s failed, session registered=%s\n' "$1" "$registered" >&2
	}
