// SPDX-License-Identifier: Apache-2.0

import codeql.files.FileSystem
import codeql.ucode.ast.internal.TreeSitter
import codeql.ucode.internal.SourceDeclaredFs
import codeql.ucode.m3.Models
import SourceLiterals

private predicate exclusivePrivate(SourceDeclaredFsOpenWxCall call) {
  call.getPermissionArgument().(UCODE::Number).getValue() = "0600"
}

private predicate readWriteReopen(NamedCall call) {
  sourceDeclaredFsCall(call, "open") and
  call.getArgument(0) instanceof UCODE::Expression and
  plainString(call.getArgument(1).(UCODE::String), "r+") and
  not exists(call.getArgument(2))
}

from NamedCall call, string path, string shape
where
  path = call.getLocation().getFile().getRelativePath() and
  path = ["usr/libexec/fwlive-poll-runtime/adaptive-state.uc", "usr/libexec/fwlive-wan-native/state.uc"] and
  call.getName() = "open" and
  if exclusivePrivate(call.(SourceDeclaredFsOpenWxCall))
  then shape = "exclusive-private-open"
  else if readWriteReopen(call)
  then shape = "read-write-reopen"
  else shape = "other-open"
select path, shape, call.getLocation().getStartLine(), call.getLocation().getStartColumn()
