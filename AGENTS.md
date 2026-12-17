# Code Comments

- Never use Swift documentation comments (`///`). Use only regular line comments (`//`).
- Add comments only where behavior, intent, constraints, or a non-obvious decision needs explanation.
- Do not comment self-explanatory code.
- Do not restate or explain function signatures unless that explanation is necessary to understand non-obvious behavior.
- Every Swift source file starts with the following MIT license header. This legal notice is an exception to the comment-minimization rules:

  ```swift
  // Copyright 2026 Kong Weirui
  // SPDX-License-Identifier: MIT
  ```

- `Package.swift` is the only exception: its required `// swift-tools-version:` declaration stays on the first line, directly before the license header.

# Nullability

- Every pointer in a header carries explicit nullability, in Objective-C and C++ headers alike: parameters, returns, members, constants, and CF types (`nonnull` / `nullable` in Objective-C, `_Nonnull` / `_Nullable` elsewhere), including `instancetype` returns.
- Never use `NS_ASSUME_NONNULL_BEGIN` / `NS_ASSUME_NONNULL_END` or `CF_ASSUME_NONNULL_BEGIN` / `CF_ASSUME_NONNULL_END`, and never remove an annotation to silence a warning or write the nullability in a comment instead.
- Each annotation follows the code's contract: `_Nonnull` when the pointer is used without a check or null would be a bug, `_Nullable` when null is a real, handled case. Never mark a pointer nullable just to be safe. When callers and the implementation disagree, raise it as a possible bug instead of picking one.
- Objective-C generic type arguments (`NSArray<NSNumber *>`) cannot carry nullability; leave them unannotated.
