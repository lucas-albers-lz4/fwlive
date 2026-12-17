// SPDX-License-Identifier: Apache-2.0

import codeql.files.FileSystem
import codeql.ucode.ast.Variables
import codeql.ucode.ast.internal.AstNodes
import codeql.ucode.ast.internal.TreeSitter
import codeql.ucode.m3.Models
import RpcSourceShapes
import SourceLiterals

private string worker() { result = "usr/libexec/fwlive-logging-status-worker.uc" }
private string statusModule() { result = "usr/libexec/fwlive-logging-status.uc" }

private predicate cursorCall(NamedCall call) {
  call.getName() = "cursor" and exactArguments(call, 0) and
  namedSourceImport(call.getFunction().(UCODE::Identifier), "uci")
}

private predicate cursorOrNull(UCODE::TernaryExpression init) {
  cursorCall(init.getConsequence().(NamedCall)) and init.getAlternative() instanceof UCODE::Null
  or
  cursorCall(init.getAlternative().(NamedCall)) and init.getConsequence() instanceof UCODE::Null
}

private predicate configFormal(UCODE::CallExpression call, UCODE::AstNode receiver) {
  exists(UCODE::FunctionDeclaration fn, Variable config |
    fn.getName().getValue() = "wanSelection" and call.getParent*() = fn.getBody() and
    readsLocal(receiver, config) and
    config.getAstNode() = TIdentifier(fn.getParameters().getChild(0).(UCODE::Identifier)) and
    not exists(VariableWriteAccess write | write.getVariable() = config)
  )
}

private predicate firewallRead(UCODE::CallExpression call, string path, string shape) {
  exists(UCODE::MemberExpression member |
    member = call.getFunction() and
    member.getObject().(UCODE::Identifier).getValue() = "config" and
    exists(member.getOptionalChain()) and
    plainString(call.getArguments().getChild(0).(UCODE::String), "firewall") and
    (
      path = worker() and member.getProperty().getValue() = "load" and exactArguments(call, 1) and
      cursorOrNull(stableInitializer(member.getObject()).(UCODE::TernaryExpression)) and
      shape = "firewall-load"
      or
      path = statusModule() and member.getProperty().getValue() = "foreach" and exactArguments(call, 3) and
      configFormal(call, member.getObject()) and
      call.getArguments().getChild(1) instanceof UCODE::Null and
      call.getArguments().getChild(2) instanceof UCODE::ArrowFunction and
      shape = "firewall-foreach"
    )
  )
}

from UCODE::CallExpression call, string path, string shape
where
  path = call.getLocation().getFile().getRelativePath() and path = [worker(), statusModule()] and
  (
    call.(NamedCall).getName() = "cursor" and
    (if path = worker() and cursorCall(call.(NamedCall))
    then shape = "uci-cursor" else shape = "other-cursor")
    or
    exists(string method |
      method = memberName(call.getFunction()) and
      method in ["load", "foreach", "set", "add", "delete", "rename", "reorder",
        "save", "commit", "revert", "list_append", "list_remove", "unload"] and
      (if exists(string expected | firewallRead(call, path, expected))
      then firewallRead(call, path, shape) else shape = "other-" + method)
    )
  )
select path, shape, call.getLocation().getStartLine(), call.getLocation().getStartColumn()
