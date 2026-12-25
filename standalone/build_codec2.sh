#!/bin/bash
# Uses the bundled codec2 source in ../freedv (no download, no cmake).
exec bash "$(cd "$(dirname "$0")/.." && pwd)/freedv/build_codec2.sh"
