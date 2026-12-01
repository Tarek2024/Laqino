# Compatibility shim (restructure stage 2). Implementation moved to domains/lsocial.py.
# sys.modules aliasing keeps `import lsocial` and monkeypatching identical (same module object).
import sys
import domains.lsocial as _impl
sys.modules[__name__] = _impl
