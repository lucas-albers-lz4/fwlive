// SPDX-License-Identifier: Apache-2.0

import codeql.files.FileSystem
import codeql.ucode.ast.internal.TreeSitter
import codeql.ucode.m3.Models

private predicate watchedSource(string path) {
  path = "usr/libexec/fwlive-wan-native/installed-entry.uc" or
  path = "usr/libexec/fwlive-wan-native/preflight-entry.uc"
}

private predicate plainString(UCODE::String literal, string value) {
  literal.getChild(0).(UCODE::StringFragment).getValue() = value and
  not exists(literal.getChild(1))
}

private predicate fixedFirewallReload(BuiltinSystemCall call) {
  exists(UCODE::Array command |
    command = call.getArgument(0) and
    not exists(int i | i != 0 and exists(call.getArgument(i))) and
    not exists(call.getOptionalChain()) and
    plainString(command.getChild(0).(UCODE::String), "/bin/sh") and
    plainString(command.getChild(1).(UCODE::String), "-c") and
    plainString(command.getChild(2).(UCODE::String), "exec /etc/init.d/firewall reload >&2") and
    not exists(int i | i > 2 and exists(command.getChild(i)))
  )
}

from NamedCall call, string path, string shape
where
  path = call.getLocation().getFile().getRelativePath() and
  watchedSource(path) and
  call.getName() = "system" and
  if fixedFirewallReload(call.(BuiltinSystemCall))
  then shape = "fixed-firewall-reload"
  else shape = "other-direct-system"
select path, shape, call.getLocation().getStartLine(), call.getLocation().getStartColumn()
