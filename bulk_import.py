# Compatibility entry point. Canonical implementation: domains/bulk_import.py
import sys
import domains.bulk_import as _impl
sys.modules[__name__] = _impl
