#!/bin/sh
# Usage: bytecode_eq.sh <base-ref> <branch> [-v]  (run in the repo root)
# Per changed Lua file: compile old and new under the same chunk name, drop line numbers and upvalue-name comments,
# compare instructions. "same" = only local names, comments or layout changed. "DIFF n" = review by hand (-v prints it).
base=$1; branch=$2; verbose=$3
tmp=$(mktemp -d); mkdir "$tmp/a" "$tmp/b"
norm() {
	(cd "$1" && luajit -bl x.lua 2>&1) | sed -E \
		-e 's/^-- BYTECODE -- .*$/-- fn/' \
		-e 's/^([0-9]{4}) +(=>)? */\1 /' \
		-e 's/; x\.lua:[0-9]+$//' \
		-e 's/^([0-9]{4} U[A-Z]+ .*); [A-Za-z_][A-Za-z_0-9]*$/\1/'
}
for f in $(git diff --name-only "$base" "$branch" -- '*.lua'); do
	git show "$base:$f" > "$tmp/a/x.lua" 2>/dev/null || { echo "new $f"; continue; }
	git show "$branch:$f" > "$tmp/b/x.lua"
	norm "$tmp/a" > "$tmp/old.bc"; norm "$tmp/b" > "$tmp/new.bc"
	n=$(diff "$tmp/old.bc" "$tmp/new.bc" | grep -c '^[<>]')
	if [ "$n" = 0 ]; then echo "same $f"; else echo "DIFF $n $f"; [ -n "$verbose" ] && diff "$tmp/old.bc" "$tmp/new.bc" | head -16; fi
done
rm -rf "$tmp"
