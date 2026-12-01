# Compatibility shim (restructure stage 2). Implementation moved to domains/overview.py.
# sys.modules aliasing keeps `import overview` and monkeypatching identical (same module object).
import sys
import domains.overview as _impl
sys.modules[__name__] = _impl
