#!/usr/bin/env bash
echo "=== $1"
build/linux/tests/tandem-tests --test-case="a mod's slow motion*"
ctest --preset linux -R relay-loopback --output-on-failure | tail -60
exit 0
