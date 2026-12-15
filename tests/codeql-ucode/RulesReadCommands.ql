// SPDX-License-Identifier: Apache-2.0

import codeql.files.FileSystem
import codeql.ucode.ast.Variables
import codeql.ucode.ast.internal.TreeSitter
import codeql.ucode.ast.internal.AstNodes
import codeql.ucode.m3.Models
import SourceLiterals

private predicate forwardsCommand(UCODE::FunctionDeclaration helper, NamedFsPopenCall call) {
  exists(UCODE::Identifier formal, UCODE::Identifier arg, VariableReadAccess read |
    helper.getName().getValue() = "readLines" and
    helper.getParent() instanceof UCODE::Program and
    call.getParent*() = helper.getBody() and
    not exists(UCODE::AstNode nested |
      nested = call.getParent+() and nested.getParent*() = helper.getBody() and
      (nested instanceof UCODE::FunctionDeclaration or nested instanceof UCODE::FunctionExpression or
        nested instanceof UCODE::ArrowFunction)
    ) and
    formal = helper.getParameters().getChild(0) and
    arg = call.getArgument(0) and
    read.getAstNode() = TIdentifier(arg) and
    read.getVariable().getAstNode() = TIdentifier(formal) and
    not exists(VariableWriteAccess write | write.getVariable() = read.getVariable()) and
    plainString(call.getArgument(1).(UCODE::String), "r") and
    not exists(call.getArgument(2))
  )
}

private predicate fixedCaller(NamedCall call, string shape) {
  exists(UCODE::FunctionDeclaration helper, NamedFsPopenCall sink |
    sameFileCall(call, helper) and forwardsCommand(helper, sink) and
    call.getArgument(1) instanceof UCODE::ArrowFunction and
    not exists(call.getArgument(2)) and
    (
      plainString(call.getArgument(0).(UCODE::String), "exec uci -q show firewall 2>/dev/null") and
      shape = "fixed-uci-read"
      or
      plainString(call.getArgument(0).(UCODE::String), "exec nft list ruleset 2>/dev/null") and
      shape = "fixed-nft-read"
    )
  )
}

from NamedCall call, string path, string shape
where
  path = call.getLocation().getFile().getRelativePath() and
  path = ["usr/libexec/fwlive-poll-runtime/rules.uc", "controls/reassigned-rules.uc"] and
  (
    call.getName() = "readLines" and
    (if exists(string supported | fixedCaller(call, supported)) then fixedCaller(call, shape) else shape = "other-read-lines")
    or
    call.getName() = "popen" and
    (
      if exists(UCODE::FunctionDeclaration helper | forwardsCommand(helper, call.(NamedFsPopenCall)))
      then shape = "forwarded-read"
      else shape = "other-popen"
    )
  )
select path, shape, call.getLocation().getStartLine(), call.getLocation().getStartColumn()
