// SPDX-License-Identifier: Apache-2.0

import codeql.files.FileSystem
import codeql.ucode.ast.internal.TreeSitter
import SourceLiterals

private predicate exactArgs(UCODE::CallExpression call, int arity) {
  not exists(call.getOptionalChain()) and
  arity = count(int i | call.getArguments().getChild(i) instanceof UCODE::Expression) and
  not exists(UCODE::AstNode arg | arg = call.getArguments().getChild(_) |
    not arg instanceof UCODE::Expression
  )
}

private predicate expectedOperation(UCODE::CallExpression call, UCODE::MemberExpression member,
    string method, string shape) {
  not exists(member.getOptionalChain()) and
  plainString(call.getArguments().getChild(0).(UCODE::String), "firewall") and
  exists(string receiver | receiver = member.getObject().(UCODE::Identifier).getValue() |
    (
      receiver = "writer" and
      plainString(call.getArguments().getChild(2).(UCODE::String), "log") and
      (method = "set" and exactArgs(call, 4) or method = "delete" and exactArgs(call, 3))
      or
      exactArgs(call, 1) and
      (receiver = "writer" and method = ["save", "revert"] or
        receiver = "staged" and method = ["commit", "revert"])
    ) and
    shape = receiver + "-" + method
  )
}

from UCODE::CallExpression call, UCODE::MemberExpression member, string path, string method, string shape
where
  path = call.getLocation().getFile().getRelativePath() and
  path = "usr/libexec/fwlive-wan-native/direct.uc" and
  member = call.getFunction() and
  method = member.getProperty().getValue() and
  method = ["set", "delete", "save", "revert", "commit"] and
  if exists(string supported | expectedOperation(call, member, method, supported))
  then expectedOperation(call, member, method, shape)
  else shape = "other-" + method
select path, shape, call.getLocation().getStartLine(), call.getLocation().getStartColumn()
