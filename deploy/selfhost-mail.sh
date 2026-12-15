#!/bin/sh
# Decides how a self-hosted install sends sign-in mail and prints the answer on stdout: `real` or `trial`.
#   usage: selfhost-mail.sh [env file]     (make selfhost-up passes .env; make helm-selfhost passes nothing)
# `real`  BREVO_API_KEY and BREVO_FROM_EMAIL are set (in the environment, or in the env file): codes are emailed, and
#         MAIL_LOG_ONLY stays off.
# `trial` no key, and APPARULE_TRIAL=1 says so: MAIL_LOG_ONLY=true writes every sign-in code to the common pod's log, so
#         anyone who can read the logs can sign in as anyone. For a throwaway trial only, never for real users.
# Neither: exit 2 with no output, so a missing key can never turn into log-only mail by accident.
set -eu
file=${1:-}
from_file() { # name: the value in the env file, or empty
	[ -n "$file" ] && [ -f "$file" ] || return 0
	sed -n "s/^$1=//p" "$file" | tail -n 1 | tr -d '"' | tr -d "'"
}
key=${BREVO_API_KEY:-$(from_file BREVO_API_KEY)}
from=${BREVO_FROM_EMAIL:-$(from_file BREVO_FROM_EMAIL)}
if [ -n "$key" ]; then
	[ -n "$from" ] || { echo "selfhost: BREVO_API_KEY is set but BREVO_FROM_EMAIL is not (the sender address)" >&2; exit 2; }
	echo real
elif [ "${APPARULE_TRIAL:-}" = 1 ]; then
	cat >&2 <<'W'

  ##################################################################################
  # TRIAL MODE: no BREVO_API_KEY, so sign-in codes are written to the logs.        #
  # Anyone who can read the logs can sign in as any user. Not for real users.      #
  # For real mail set BREVO_API_KEY and BREVO_FROM_EMAIL (docs/setup.md).          #
  ##################################################################################

W
	echo trial
else
	cat >&2 <<'W'
selfhost: no mail key. Sign-in codes are emailed through Brevo, so set BREVO_API_KEY and BREVO_FROM_EMAIL
(docs/setup.md), or, for a throwaway trial where codes go to the logs, run with APPARULE_TRIAL=1.
W
	exit 2
fi
