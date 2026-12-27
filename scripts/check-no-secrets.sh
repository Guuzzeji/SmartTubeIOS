#!/usr/bin/env bash
set -euo pipefail
if git ls-files | grep -E '\.(p8|p12|mobileprovision|env)$' ; then
  echo "ERROR: secret file is tracked" >&2; exit 1
fi
echo "ok: no secrets tracked"
