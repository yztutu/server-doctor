#!/usr/bin/env bash
# smoke test: syntax + dry sections that need no network root
set -e
bash -n "$(dirname "$0")/../server-doctor.sh"
echo "syntax OK"
grep -q "server-doctor v3" "$(dirname "$0")/../server-doctor.sh" && echo "version marker OK"
echo "smoke passed"
