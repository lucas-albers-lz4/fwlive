/* SPDX-License-Identifier: Apache-2.0 */
#ifndef FWLIVE_NATIVE_REPLY_H
#define FWLIVE_NATIVE_REPLY_H

#include <stddef.h>

struct blob_attr;

#define LOG_MAX_ROWS 2000U
#define LOG_BLOB_BYTES (4U * 1024U * 1024U)
#define LOG_JSON_BYTES (4U * 1024U * 1024U)

/* The output budget includes the newline which the caller supplies. */
char *format_log_reply(struct blob_attr *data, unsigned int requested,
		       size_t blob_limit, size_t json_limit);

#endif
