// SPDX-License-Identifier: Apache-2.0

import codeql.files.FileSystem
import codeql.ucode.m3.Models

// Fixture database only. Prove that even the out-of-scope call was extracted.
from NamedCall call
where
  call.getName() = "system" and
  call.getLocation().getFile().getRelativePath().matches("usr/libexec/fwlive-wan-native/%")
select call.getLocation().getFile().getRelativePath(), call.getLocation().getStartLine()
