# Compatibility entry point. Canonical implementation: domains/account.py
import sys
import domains.account as _impl
sys.modules[__name__] = _impl
