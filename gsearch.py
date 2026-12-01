# Compatibility shim (restructure stage 2). Implementation moved to domains/gsearch.py.
# sys.modules aliasing keeps `import gsearch` and monkeypatching identical (same module object).
import sys
import domains.gsearch as _impl
sys.modules[__name__] = _impl
