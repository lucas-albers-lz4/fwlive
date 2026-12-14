	 $0 == "\t\t\t\tbuild_rules_map" {
	  print "\t\t\t\t. /usr/libexec/fwlive-poll/admission.sh"
	  print "\t\t\t\t. /usr/libexec/fwlive-poll/peer-dispatch.sh"
	  print "\t\t\t\tpeer_dispatch " mode " rules"
	  rules++; next
	 }
	 $0 == "\t\t\t\tresolve_addresses \"${3:-}\"" {
	  print "\t\t\t\t. /usr/libexec/fwlive-poll/admission.sh"
	  print "\t\t\t\t. /usr/libexec/fwlive-poll/peer-dispatch.sh"
	  print "\t\t\t\tpeer_dispatch " mode " resolve \"${3:-}\""
	  resolve++; next
	 }
