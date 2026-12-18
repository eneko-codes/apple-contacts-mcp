#!/bin/bash
set -euo pipefail

ROOT="${CHECK_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

FOUND="$(grep -rnE 'NSAppleScript|OSAScript|OSACompile|osascript|ScriptingBridge|SBApplication|SBObject|SBElementArray' "$ROOT/Sources" "$ROOT/Package.swift" || true)"

if [ -n "$FOUND" ]; then
  echo "$FOUND" >&2
  echo "!! AppleScript and Scripting Bridge are not used in this repository: a script is text that has to be escaped, runs outside the checks of the events it sends, and a refused read can become an empty value." >&2
  echo "!! Send Apple events through ContactsConnection (Sources/ContactsMCPCore/AppleEvents.swift), build them from ContactsTerms (ContactsDictionary.swift) and read replies through ContactsSession (ContactsSession.swift)." >&2
  exit 1
fi

echo "    no AppleScript and no Scripting Bridge"
