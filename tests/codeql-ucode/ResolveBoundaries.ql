// SPDX-License-Identifier: Apache-2.0

import codeql.files.FileSystem
import codeql.ucode.DataFlow
import codeql.ucode.ast.Variables
import codeql.ucode.ast.internal.AstNodes
import codeql.ucode.ast.internal.TreeSitter
import codeql.ucode.m3.Models
import RpcSourceShapes
import SourceLiterals

private predicate requestBytes(UCODE::AstNode node) {
  exists(UCODE::Identifier id |
    id = node and id.getValue() = "REQUEST_BYTES" and namedSourceImport(id, "./resolve.uc")
  )
}

private predicate boundedInput(UCODE::AstNode value) {
  exists(UCODE::CallExpression read, UCODE::MemberExpression member, UCODE::BinaryExpression bound |
    read = stableInitializer(value) and member = read.getFunction() and
    directMember(member, "stdin", "read") and
    namedSourceImport(member.getObject().(UCODE::Identifier), "fs") and exactArguments(read, 1) and
    bound = read.getArguments().getChild(0) and bound.getOperator() = "+" and
    requestBytes(bound.getLeft()) and bound.getRight().(UCODE::Number).getValue() = "1"
  )
}

private predicate andComponent(UCODE::AstNode root, UCODE::AstNode component) {
  root = component or
  exists(UCODE::BinaryExpression conjunction |
    root = conjunction and conjunction.getOperator() = "&&" and
    (andComponent(conjunction.getLeft(), component) or andComponent(conjunction.getRight(), component))
  )
}

private predicate localBuiltinCall(NamedCall call, string name, int arity) {
  call.getName() = name and exactArguments(call, arity) and
  unshadowedName(call.getFunction().(UCODE::Identifier)) and
  not exists(UCODE::ImportStatement imp |
    imp.getLocation().getFile() = call.getLocation().getFile() and importedLocalName(imp, name)
  )
}

private predicate byteCheck(UCODE::BinaryExpression test, Variable value) {
  exists(NamedCall size |
    test.getOperator() = "<=" and requestBytes(test.getRight()) and
    size = test.getLeft() and localBuiltinCall(size, "length", 1) and
    readsLocal(size.getArgument(0), value)
  )
}

private predicate nulCheck(UCODE::BinaryExpression test, Variable value) {
  exists(NamedCall search, NamedCall nul |
    test.getOperator() = "<" and test.getRight().(UCODE::Number).getValue() = "0" and
    search = test.getLeft() and localBuiltinCall(search, "index", 2) and
    readsLocal(search.getArgument(0), value) and nul = search.getArgument(1) and
    localBuiltinCall(nul, "chr", 1) and nul.getArgument(0).(UCODE::Number).getValue() = "0"
  )
}

private predicate stringCheck(UCODE::BinaryExpression test, Variable value) {
  exists(NamedCall valueType |
    test.getOperator() = ["==", "==="] and plainString(test.getRight().(UCODE::String), "string") and
    valueType = test.getLeft() and localBuiltinCall(valueType, "type", 1) and
    readsLocal(valueType.getArgument(0), value)
  )
}

private predicate guardedParse(NamedCall parse) {
  localBuiltinCall(parse, "json", 1) and boundedInput(parse.getArgument(0)) and
  exists(Variable value, UCODE::IfStatement guard, UCODE::AstNode condition,
    UCODE::BinaryExpression size, UCODE::BinaryExpression noNul, UCODE::BinaryExpression isString |
    readsLocal(parse.getArgument(0), value) and
    parse.getParent+() = guard.getConsequence() and
    not exists(UCODE::AstNode nested |
      nested = parse.getParent+() and nested.getParent*() = guard.getConsequence() and
      (nested instanceof UCODE::FunctionDeclaration or nested instanceof UCODE::FunctionExpression or
        nested instanceof UCODE::ArrowFunction)
    ) and
    condition = guard.getCondition().getChild() and
    andComponent(condition, size) and byteCheck(size, value) and
    andComponent(condition, noNul) and nulCheck(noNul, value) and
    andComponent(condition, isString) and stringCheck(isString, value)
  )
}

/** A modeled local path to argument zero. The imported body and callback are out of scope. */
private predicate receivesParse(NamedCall call) {
  exactArguments(call, 4) and
  namedSourceImport(call.getFunction().(UCODE::Identifier), "./resolve.uc") and
  exists(NamedCall parse, DataFlow::ExprNode source, DataFlow::ExprNode target |
    guardedParse(parse) and
    toTreeSitter(source.asExpr().getAstNode()) = parse and
    toTreeSitter(target.asExpr().getAstNode()) = call.getArgument(0) and
    DataFlow::localFlowStep+(source, target)
  )
}

private predicate unchangedFormal(Variable variable, UCODE::FunctionDeclaration fn, int index) {
  variable.getAstNode() = TIdentifier(fn.getParameters().getChild(index).(UCODE::Identifier)) and
  not exists(VariableWriteAccess write | write.getVariable() = variable)
}

private predicate ptrOptions(UCODE::Object options, Variable timeout) {
  exists(UCODE::Array types |
    types = options.getChild(0).(UCODE::Pair).getValue() and
    options.getChild(0).(UCODE::Pair).getKey().(UCODE::PropertyIdentifier).getValue() = "type" and
    plainString(types.getChild(0).(UCODE::String), "PTR") and not exists(types.getChild(1))
  ) and
  options.getChild(1).(UCODE::Pair).getKey().(UCODE::PropertyIdentifier).getValue() = "retries" and
  options.getChild(1).(UCODE::Pair).getValue().(UCODE::Number).getValue() = "1" and
  exists(UCODE::ShorthandPropertyIdentifier property, VariableReadAccess read |
    property = options.getChild(2) and property.getValue() = "timeout" and
    read.getAstNode() = TShorthandPropertyIdentifier(property) and read.getVariable() = timeout
  ) and
  not exists(options.getChild(3))
}

private predicate resolvLoad(NamedCall load) {
  localBuiltinCall(load, "require", 1) and
  plainString(load.getArgument(0).(UCODE::String), "resolv")
}

private predicate resolverReceiver(UCODE::AstNode node) {
  exists(Variable dns, UCODE::VariableDeclarator declaration |
    readsLocal(node, dns) and dns.getAstNode() = TVariableDeclarator(declaration) and
    (
      resolvLoad(declaration.getValue().(NamedCall)) or
      not exists(declaration.getValue()) and
      exists(VariableWriteAccess write |
        write.getVariable() = dns and resolvLoad(write.getAssignedRhs().(NamedCall))
      )
    ) and
    forall(VariableWriteAccess write | write.getVariable() = dns |
      write.getAssignedRhs() instanceof UCODE::Null or
      resolvLoad(write.getAssignedRhs().(NamedCall))
    )
  )
}

private predicate ptrQuery(UCODE::CallExpression call) {
  directMember(call.getFunction(), "dns", "query") and exactArguments(call, 2) and
  resolverReceiver(call.getFunction().(UCODE::MemberExpression).getObject()) and
  exists(NamedCall owner, UCODE::FunctionDeclaration converter, UCODE::FunctionDeclaration thunk,
    Variable address, Variable timeout |
    owner = stableInitializer(call.getArguments().getChild(0)) and
    converter.getName().getValue() = "reverse_owner" and sameFileCall(owner, converter) and
    exactArguments(owner, 1) and
    thunk.getName().getValue() = "ptr" and call.getParent*() = thunk.getBody() and
    readsLocal(owner.getArgument(0), address) and
    unchangedFormal(address, thunk, 0) and unchangedFormal(timeout, thunk, 1) and
    ptrOptions(stableInitializer(call.getArguments().getChild(1)).(UCODE::Object), timeout)
  )
}

from UCODE::CallExpression call, string path, string shape
where
  path = call.getLocation().getFile().getRelativePath() and
  path = "usr/libexec/fwlive-poll-runtime/resolve-stdin.uc" and
  (
    call.(NamedCall).getName() = "json" and
    (if guardedParse(call.(NamedCall)) then shape = "bounded-parse" else shape = "other-parse")
    or
    call.(NamedCall).getName() = "resolve" and
    (if receivesParse(call.(NamedCall)) then shape = "parsed-request" else shape = "other-request")
    or
    call.(NamedCall).getName() = "require" and
    (if resolvLoad(call.(NamedCall)) then shape = "resolv-load" else shape = "other-load")
    or
    memberName(call.getFunction()) = "query" and
    (if ptrQuery(call) then shape = "ptr-query" else shape = "other-query")
  )
select path, shape, call.getLocation().getStartLine(), call.getLocation().getStartColumn()
