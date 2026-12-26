#!/bin/sh
# Use this verifier and PEM from a trusted desktop checkout.
set -eu
test "$#" -eq 1 || { echo "Usage: $0 package.deb" >&2; exit 2; }
dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
file=$(realpath "$1")
openssl dgst -sha256 -verify "$dir/hanasand-linux.pem" -signature "$file.sig" "$file"
