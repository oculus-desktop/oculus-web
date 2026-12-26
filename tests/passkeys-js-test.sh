#!/bin/sh
# node --test, leaving an lcov report where the shared CI looks for one. usage: passkeys-js-test.sh <source folder>
cd "$1" || exit 1
if [ -n "$COVERAGE_DIR" ]; then
    exec node --experimental-test-coverage --test-reporter=spec --test-reporter-destination=stdout \
        --test-reporter=lcov --test-reporter-destination="$COVERAGE_DIR/passkeys-js.lcov" tests/passkeys-js-test.mjs
fi
exec node tests/passkeys-js-test.mjs
