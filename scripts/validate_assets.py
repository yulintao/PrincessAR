#!/usr/bin/env python3
"""P1 wrapper: validate the license registry and refresh the asset manifest.

    python scripts/validate_assets.py [--for-release]
"""

import os
import sys

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools", "validation"))

import validate_assets  # noqa: E402

if __name__ == "__main__":
    raise SystemExit(validate_assets.main(sys.argv[1:]))
