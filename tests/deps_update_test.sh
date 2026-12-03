#!/usr/bin/env bash
set -euo pipefail

python="$1"
update_script="$2"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$work"

fail() {
  echo "deps update test failed: $*" >&2
  exit 1
}

assert_file_equals() {
  local expected="$1" actual="$2"
  cmp -s "$expected" "$actual" || {
    echo "--- expected" >&2
    cat "$expected" >&2
    echo "--- actual" >&2
    cat "$actual" >&2
    fail "unexpected content in $actual"
  }
}

mkdir -p fake-bin
cat > fake-bin/nix <<'FAKE_NIX'
#!/bin/sh
set -eu
case "${3:-}" in
  *'^*') ;;
  *)
    echo "fake nix: expected a drv^* argument, got '${3:-}'" >&2
    exit 2
    ;;
esac
drv="${3%^*}"
if [ -n "${NIX_CALL_LOG:-}" ]; then
  printf '%s\n' "$drv" >> "$NIX_CALL_LOG"
fi
case "$drv" in
  */ok.drv)
    printf "error: hash mismatch in fixed-output derivation '%s':\n         specified: sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=\n            got:    sha256-okokokokokokokokokokokokokokokokokokokokoko=\n" "$drv" >&2
    exit 1
    ;;
  */multi.drv)
    printf "error: hash mismatch in fixed-output derivation '%s':\n         specified: sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=\n            got:    sha256-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb=\n            got:    sha256-ccccccccccccccccccccccccccccccccccccccccccc=\n" "$drv" >&2
    exit 1
    ;;
  */none.drv)
    echo "error: build failed" >&2
    exit 1
    ;;
  */success.drv)
    exit 0
    ;;
  */other.drv)
    printf "error: hash mismatch in fixed-output derivation '/nix/store/other-source.drv':\n         specified: sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=\n            got:    sha256-ddddddddddddddddddddddddddddddddddddddddddd=\n" >&2
    exit 1
    ;;
  */mixed.drv)
    printf "error: hash mismatch in fixed-output derivation '/nix/store/other-source.drv':\n         specified: sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=\n            got:    sha256-ddddddddddddddddddddddddddddddddddddddddddd=\n\nerror: hash mismatch in fixed-output derivation '%s':\n         specified: sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=\n            got:    sha256-eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee=\n" "$drv" >&2
    exit 1
    ;;
  */consecutive.drv)
    printf "error: hash mismatch in fixed-output derivation '%s':\n         specified: sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=\n            got:    sha256-ggggggggggggggggggggggggggggggggggggggggggg=\nerror: hash mismatch in fixed-output derivation '/nix/store/next-source.drv':\n         specified: sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=\n            got:    sha256-hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh=\n" "$drv" >&2
    exit 1
    ;;
  */two-a.drv)
    printf "error: hash mismatch in fixed-output derivation '%s':\n         specified: sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=\n            got:    sha256-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa=\n" "$drv" >&2
    exit 1
    ;;
  */two-b.drv)
    printf "error: hash mismatch in fixed-output derivation '%s':\n         specified: sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=\n            got:    sha256-fffffffffffffffffffffffffffffffffffffffffff=\n" "$drv" >&2
    exit 1
    ;;
  *)
    echo "unexpected drv: $drv" >&2
    exit 1
    ;;
esac
FAKE_NIX
chmod +x fake-bin/nix

export PATH="$work/fake-bin:$PATH"
export NIX_CALL_LOG="$work/nix-calls.log"
: > "$NIX_CALL_LOG"

run_update() {
  "$python" "$update_script" "$@"
}

cat > ok.json <<'JSON'
{"ok": "/nix/store/ok.drv"}
JSON
cat > expected-ok.json <<'JSON'
{
  "ok": "sha256-okokokokokokokokokokokokokokokokokokokokoko="
}
JSON

cat > multi.json <<'JSON'
{"multi": "/nix/store/multi.drv"}
JSON
cat > none.json <<'JSON'
{"none": "/nix/store/none.drv"}
JSON
cat > success.json <<'JSON'
{"success": "/nix/store/success.drv"}
JSON
cat > other.json <<'JSON'
{"other": "/nix/store/other.drv"}
JSON
cat > mixed.json <<'JSON'
{"mixed": "/nix/store/mixed.drv"}
JSON
cat > expected-mixed.json <<'JSON'
{
  "mixed": "sha256-eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee="
}
JSON

cat > consecutive.json <<'JSON'
{"consecutive": "/nix/store/consecutive.drv"}
JSON
cat > expected-consecutive.json <<'JSON'
{
  "consecutive": "sha256-ggggggggggggggggggggggggggggggggggggggggggg="
}
JSON

cat > two.json <<'JSON'
{"b": "/nix/store/two-b.drv", "a": "/nix/store/two-a.drv"}
JSON
cat > expected-two.json <<'JSON'
{
  "a": "sha256-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa=",
  "b": "sha256-fffffffffffffffffffffffffffffffffffffffffff="
}
JSON

mkdir -p root

run_update --targets ok.json --root root --default-output deps.lock.json
assert_file_equals expected-ok.json root/deps.lock.json

run_update --targets ok.json --root root --default-output ignored.json --output custom.json
assert_file_equals expected-ok.json root/custom.json
test ! -e root/ignored.json || fail "the default output was written despite --output"

mkdir -p absolute
run_update --targets ok.json --root missing-root --output "$work/absolute/deps.json"
assert_file_equals expected-ok.json absolute/deps.json

run_update --targets two.json --root root --output two.lock.json
assert_file_equals expected-two.json root/two.lock.json

mkdir -p root/nested
run_update --targets ok.json --root root --output nested/deps.json
assert_file_equals expected-ok.json root/nested/deps.json

mkdir -p symlink
printf 'old\n' > symlink/real.json
ln -s real.json symlink/link.json
run_update --targets ok.json --root symlink --output link.json
assert_file_equals expected-ok.json symlink/real.json
test -L symlink/link.json || fail "the symlink was replaced"

printf 'old\n' > root/existing.lock.json
run_update --targets ok.json --root root --output existing.lock.json
assert_file_equals expected-ok.json root/existing.lock.json

printf '{}\n' > empty.json
run_update --targets empty.json --root root --output empty.lock.json
printf '{}\n' > expected-empty.json
assert_file_equals expected-empty.json root/empty.lock.json

if run_update --targets ok.json --root root --output missing/deps.json 2>missing.err; then
  fail "a missing output directory was accepted"
fi
grep -q "output directory does not exist" missing.err || fail "unexpected error: $(cat missing.err)"

if run_update --targets ok.json --root missing-root --output deps.json 2>root.err; then
  fail "a missing root was accepted"
fi
grep -q "root is not a directory" root.err || fail "unexpected error: $(cat root.err)"

mkdir -p root/dir.lock.json
if run_update --targets ok.json --root root --output dir.lock.json 2>dir.err; then
  fail "an output directory was accepted"
fi
grep -q "output is a directory" dir.err || fail "unexpected error: $(cat dir.err)"

if run_update --targets none.json --root root --output none.lock.json 2>none.err; then
  fail "a build without got: was accepted"
fi
grep -q "expected exactly one hash mismatch" none.err || fail "unexpected error: $(cat none.err)"

if run_update --targets multi.json --root root --output multi.lock.json 2>multi.err; then
  fail "multiple got: hashes were accepted"
fi
grep -q "found 2" multi.err || fail "unexpected error: $(cat multi.err)"

if run_update --targets other.json --root root --output other.lock.json 2>other.err; then
  fail "a mismatch for another drv was accepted"
fi
grep -q "found none" other.err || fail "unexpected error: $(cat other.err)"

run_update --targets mixed.json --root root --output mixed.lock.json
assert_file_equals expected-mixed.json root/mixed.lock.json

run_update --targets consecutive.json --root root --output consecutive.lock.json
assert_file_equals expected-consecutive.json root/consecutive.lock.json

if run_update --targets success.json --root root --output success.lock.json 2>success.err; then
  fail "a successful build was accepted"
fi
grep -q "the build succeeded" success.err || fail "unexpected error: $(cat success.err)"

printf '[]\n' > invalid.json
if run_update --targets invalid.json --root root --output invalid.lock.json 2>invalid.err; then
  fail "a non-object targets file was accepted"
fi
grep -q "targets must be a JSON object" invalid.err || fail "unexpected error: $(cat invalid.err)"

cat > dup.json <<'JSON'
{"b": "/nix/store/ok.drv", "a": "/nix/store/ok.drv"}
JSON
cat > expected-dup.json <<'JSON'
{
  "a": "sha256-okokokokokokokokokokokokokokokokokokokokoko=",
  "b": "sha256-okokokokokokokokokokokokokokokokokokokokoko="
}
JSON
: > "$NIX_CALL_LOG"
run_update --targets dup.json --root root --output dup.lock.json
assert_file_equals expected-dup.json root/dup.lock.json
test "$(wc -l < "$NIX_CALL_LOG")" -eq 1 || fail "the same drv was built more than once"

if run_update --targets missing-targets.json --root root --output missing-targets.lock.json 2>missing-targets.err; then
  fail "a missing targets file was accepted"
fi
grep -q "cannot read targets file" missing-targets.err || fail "unexpected error: $(cat missing-targets.err)"

printf '{\n' > broken.json
if run_update --targets broken.json --root root --output broken.lock.json 2>broken.err; then
  fail "a broken targets file was accepted"
fi
grep -q "cannot read targets file" broken.err || fail "unexpected error: $(cat broken.err)"

printf '{"bad": 123}\n' > bad-value.json
if run_update --targets bad-value.json --root root --output bad-value.lock.json 2>bad-value.err; then
  fail "a non-string target was accepted"
fi
grep -q "must be a drv path" bad-value.err || fail "unexpected error: $(cat bad-value.err)"

if run_update --targets ok.json --root root 2>no-output.err; then
  fail "an invocation without an output path was accepted"
fi
grep -q "either --output or --default-output is required" no-output.err || fail "unexpected error: $(cat no-output.err)"

if run_update --targets other.json --root root --name custom-name --output name.lock.json 2>name.err; then
  fail "a mismatch for another drv was accepted"
fi
grep -q '^custom-name:' name.err || fail "the --name prefix was not used: $(cat name.err)"

run_update --name custom-name --help >help.out 2>&1
grep -q '^usage: custom-name' help.out || fail "the --help usage did not use --name: $(cat help.out)"

if find . -name '*.tmp' -print -quit | grep -q .; then
  fail "a temporary file was left behind"
fi
