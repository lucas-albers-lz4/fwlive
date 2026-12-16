// SPDX-License-Identifier: Apache-2.0

import codeql.ucode.ast.Variables
import codeql.ucode.ast.internal.AstNodes
import codeql.ucode.ast.internal.TreeSitter
import codeql.ucode.m3.Models
import SourceLiterals

predicate exactArguments(UCODE::CallExpression call, int expected) {
  not exists(call.getOptionalChain()) and
  expected = count(int i | exists(call.getArguments().getChild(i))) and
  not exists(UCODE::AstNode arg | arg = call.getArguments().getChild(_) |
    not arg instanceof UCODE::Expression
  )
}

predicate readsLocal(UCODE::AstNode node, Variable variable) {
  exists(UCODE::Identifier id, VariableReadAccess read |
    id = node and read.getAstNode() = TIdentifier(id) and read.getVariable() = variable
  )
}

UCODE::Expression stableInitializer(UCODE::AstNode node) {
  exists(Variable variable, UCODE::VariableDeclarator decl |
    readsLocal(node, variable) and variable.getAstNode() = TVariableDeclarator(decl) and
    not exists(VariableWriteAccess write | write.getVariable() = variable) and
    result = decl.getValue()
  )
}

predicate unshadowedName(UCODE::Identifier id) {
  not exists(Variable variable | readsLocal(id, variable)) and
  not exists(UCODE::FunctionDeclaration fn |
    fn.getLocation().getFile() = id.getLocation().getFile() and
    fn.getName().getValue() = id.getValue()
  )
}

predicate namedSourceImport(UCODE::Identifier id, string moduleName) {
  unshadowedName(id) and
  exists(UCODE::ImportStatement imp |
    imp.getLocation().getFile() = id.getLocation().getFile() and
    imp.getParent() instanceof UCODE::Program and
    imp.getLocation().getEndLine() < id.getLocation().getStartLine() and
    namedImport(imp, moduleName, id.getValue()) and plainString(imp.getSource(), moduleName) and
    not exists(UCODE::ImportStatement other |
      other != imp and other.getLocation().getFile() = id.getLocation().getFile() and
      (
        importedLocalName(other, id.getValue()) or
        other.getClause().getDefault().getValue() = id.getValue() or
        other.getClause().getNamespace().getChild().getValue() = id.getValue()
      )
    )
  )
}

predicate directMember(UCODE::AstNode node, string receiver, string property) {
  exists(UCODE::MemberExpression member |
    member = node and not exists(member.getOptionalChain()) and
    member.getObject().(UCODE::Identifier).getValue() = receiver and
    member.getProperty().getValue() = property
  )
}

/** Syntactically named dot or literal bracket target, including optional accesses. */
string memberName(UCODE::AstNode target) {
  result = target.(UCODE::MemberExpression).getProperty().getValue() or
  plainString(target.(UCODE::SubscriptExpression).getIndex().(UCODE::String), result)
}
