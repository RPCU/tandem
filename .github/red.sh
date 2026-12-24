#!/usr/bin/env bash
echo "=== $1"
build/linux/tests/tandem-tests --test-case="a shaped link passes back*"
exit 0
