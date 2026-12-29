#!/bin/bash
# Read the runtime version before forming the launcher package name.
set -euo pipefail
cd "$(dirname "$0")/../.."
tag=$(sed -n 's/^#define CEUS_VERSION "\(.*\)"/\1/p' runtime/ui/launcher.mm)
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Invalid CEUS_VERSION" >&2; exit 1; }
echo "${tag#v}"
