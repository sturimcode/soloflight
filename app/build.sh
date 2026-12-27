#!/bin/sh
# Builds with the internet blocked, so a build can never fetch anything by itself.
# ./build.sh            builds everything
# ./build.sh test       runs the tests
cd "$(dirname "$0")" || exit 1
out="${BUILD_DIR:-$HOME/.cache/soloflight/build/app}"
what="${1:-build}"
[ $# -gt 0 ] && shift
offline() {
    what="$1"
    shift
    sandbox-exec -p '(version 1)(allow default)(deny network-outbound (remote ip))' \
        swift "$what" --disable-sandbox --scratch-path "$out" "$@"
}
# Most tests wait for something to happen, a few seconds at most. With too many at a time they keep each other from running, and on a busy Mac they run out of time.
export SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH="${SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH:-6}"
# The tests of whole sessions and of the download come after the long ones, which keep every core busy.
if [ "$what" = test ] && [ $# -eq 0 ]; then
    offline test --skip "SessionTests\.SessionTests|SupplyTests"
    first=$?
    offline test --skip-build --filter "SessionTests\.SessionTests|SupplyTests" && [ $first -eq 0 ]
else
    offline "$what" "$@"
fi
