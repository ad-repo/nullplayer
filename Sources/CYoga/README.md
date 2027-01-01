# CYoga

Yoga v2.0.1 (https://github.com/facebook/yoga, tag `v2.0.1`; C++14, which the package's C++17 builds — Yoga 3 needs C++20, which a per-target flag can't give under the native build system), MIT (`LICENSE`), vendored
for the Plexamp skin family, whose `style` is Yoga's (`skills/plexamp-skin-guide`). Only `yoga/` is
taken; its CMake file and module map are replaced by this target's `module.modulemap`, which exposes
the C API alone.

One change, marked `NullPlayer` in `yoga/Yoga.cpp`, as later Yoga has it: a `gap` is counted between the children in the flow, where an
absolute or hidden one at either end took one too (`PlexampMotionTests.testAnAbsoluteChildTakesNoGap`).
