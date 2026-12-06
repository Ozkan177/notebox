#!/usr/bin/env bash
# Builds the Lambda package directory (build/) that infra/aws zips with archive_file.
# boto3 is already in the Lambda Python runtime, so only pypdf is vendored.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf build
mkdir -p build
python3 -m pip install --quiet --upgrade --target build -r requirements.txt
cp handler.py build/
echo "Lambda package ready in $(pwd)/build"
