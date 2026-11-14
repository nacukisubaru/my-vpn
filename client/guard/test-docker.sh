#!/bin/bash
set -e
cd "$(dirname "$0")/../.." || exit 1
docker build -q -t myvpn-test -f client/guard/Dockerfile . || exit 1
docker run --rm --privileged --cap-add=NET_ADMIN -v "$PWD:/work" myvpn-test \
  bash /work/client/guard/test-in-container.sh
