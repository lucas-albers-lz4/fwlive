// SPDX-License-Identifier: Apache-2.0

import codeql.files.FileSystem
import codeql.ucode.ast.internal.TreeSitter
import codeql.ucode.m3.Models
import RpcSourceShapes
import SourceLiterals

private predicate builtin(UCODE::AstNode node, string name) {
  exists(UCODE::Identifier id |
    id = node and id.getValue() = name and unshadowedName(id) and
    not exists(UCODE::ImportStatement imp |
      imp.getLocation().getFile() = node.getLocation().getFile() and
      (
        importedLocalName(imp, name) or imp.getClause().getDefault().getValue() = name or
        imp.getClause().getNamespace().getChild().getValue() = name
      )
    )
  )
}

from UCODE::AstNode site, string path, string kind, string value
where
  path = site.getLocation().getFile().getRelativePath() and
  path = ["usr/libexec/fwlive-poll-runtime/guarded-reply.uc",
    "usr/libexec/fwlive-poll-runtime/poll-filter-worker.uc"] and
  (
    exists(UCODE::SubscriptExpression access |
      site = access and builtin(access.getObject(), "ARGV") and kind = "index" and
      (if access.getIndex() instanceof UCODE::Number
      then value = access.getIndex().(UCODE::Number).getValue() else value = "dynamic")
    ) or
    exists(UCODE::BinaryExpression comparison, NamedCall size |
      site = comparison and comparison.getOperator() = "!=" and
      size = comparison.getLeft() and builtin(size.getFunction(), "length") and
      exactArguments(size, 1) and builtin(size.getArgument(0), "ARGV") and
      kind = "arity" and value = comparison.getRight().(UCODE::Number).getValue()
    )
  )
select path, kind, value, site.getLocation().getStartLine(), site.getLocation().getStartColumn()
