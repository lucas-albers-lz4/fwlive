// SPDX-License-Identifier: Apache-2.0

import codeql.files.FileSystem
import codeql.ucode.ast.internal.TreeSitter
import codeql.ucode.m3.Models
import RpcSourceShapes
import SourceLiterals

private predicate guardStage(UCODE::Array command, string stage) {
  plainString(stableInitializer(command.getChild(0)).(UCODE::String),
    "/usr/libexec/fwlive-poll-runtime/guard") and
  plainString(command.getChild(1).(UCODE::String), stage) and
  command.getChild(2).(UCODE::Identifier).getValue() = "pid"
}

private predicate capture(NamedCall call, UCODE::Array command, string stage, string ms, int arity) {
  call.getName() = "captureReply" and
  namedSourceImport(call.getFunction().(UCODE::Identifier), "./reply-budget.uc") and
  exactArguments(call, arity) and command = call.getArgument(0) and
  guardStage(command, stage) and directMember(command.getChild(3), "plan", "lines") and
  call.getArgument(1).(UCODE::Number).getValue() = ms and
  call.getArgument(2) instanceof UCODE::False
}

private predicate sourceStage(NamedCall call) {
  exists(UCODE::Array command |
    capture(call, command, "source", "5500", 3) and not exists(command.getChild(4))
  )
}

private predicate filterStage(NamedCall call) {
  exists(UCODE::Array command, UCODE::TernaryExpression summary, UCODE::MemberExpression input |
    capture(call, command, "filter", "2000", 4) and
    summary = command.getChild(4) and not exists(command.getChild(5)) and
    summary.getCondition().(UCODE::Identifier).getValue() = "adaptive" and
    summary.getConsequence().(UCODE::Number).getValue() = "1" and
    summary.getAlternative().(UCODE::Number).getValue() = "0" and
    input = call.getArgument(3) and not exists(input.getOptionalChain()) and
    input.getProperty().getValue() = "file" and
    sourceStage(stableInitializer(input.getObject()).(NamedCall))
  )
}

private predicate publishStage(NamedCall call) {
  call.getName() = "publishReply" and
  namedSourceImport(call.getFunction().(UCODE::Identifier), "./reply-budget.uc") and
  exactArguments(call, 2) and filterStage(stableInitializer(call.getArgument(0)).(NamedCall)) and
  exists(UCODE::Array command |
    command = call.getArgument(1) and guardStage(command, "publish") and
    not exists(command.getChild(3))
  )
}

from NamedCall call, string path, string shape
where
  path = call.getLocation().getFile().getRelativePath() and
  path = "usr/libexec/fwlive-poll-runtime/poll-owner.uc" and
  call.getName() = ["captureReply", "publishReply"] and
  if sourceStage(call) then shape = "source"
  else if filterStage(call) then shape = "filter"
  else if publishStage(call) then shape = "publish"
  else shape = "other"
select path, shape, call.getLocation().getStartLine(), call.getLocation().getStartColumn()
