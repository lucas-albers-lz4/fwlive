// SPDX-License-Identifier: Apache-2.0

import codeql.ucode.ast.internal.TreeSitter

predicate plainString(UCODE::String literal, string value) {
  literal.getChild(0).(UCODE::StringFragment).getValue() = value and
  not exists(literal.getChild(1))
}
