# Compatibility shim (restructure stage 2). The implementation moved to domains/fcm.py.
# Aliasing sys.modules keeps `import fcm` and monkeypatching identical to before (same module object).
import sys
import domains.fcm as _impl
sys.modules[__name__] = _impl
