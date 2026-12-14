/* SPDX-License-Identifier: Apache-2.0 */
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <libubox/blobmsg_json.h>
#include "reply.h"

static void add_row(struct blob_buf *buf, const char *text, bool duplicate)
{
	void *row = blobmsg_open_table(buf, NULL);
	assert(row);
	assert(!blobmsg_add_string(buf, "msg", text));
	assert(!blobmsg_add_u32(buf, "id", 0));
	assert(!blobmsg_add_u32(buf, "priority", 4));
	assert(!blobmsg_add_u32(buf, "source", 0));
	assert(!blobmsg_add_u64(buf, "time", 1717171717000));
	if (duplicate)
		assert(!blobmsg_add_u32(buf, "id", 2));
	blobmsg_close_table(buf, row);
}

static void compare(struct blob_attr *data, unsigned int requested)
{
	char *stock = blobmsg_format_json_indent(data, true, 0);
	assert(stock);
	const size_t blob = blob_pad_len(data);
	const size_t serialized = strlen(stock) + 1;
	char *reply = format_log_reply(data, requested, blob, serialized);
	assert(reply && !strcmp(stock, reply));
	assert(!format_log_reply(data, requested, blob - 1, serialized));
	assert(!format_log_reply(data, requested, blob, serialized - 1));
	free(reply);
	free(stock);
}

int main(void)
{
	struct blob_buf buf = { 0 };
	assert(!blob_buf_init(&buf, 0));
	void *array = blobmsg_open_array(&buf, "log");
	assert(array);
	blobmsg_close_array(&buf, array);
	compare(buf.head, 50);

	assert(!blob_buf_init(&buf, 0));
	array = blobmsg_open_array(&buf, "log");
	assert(array);
	add_row(&buf, "routine message \t\r\n\b\v \"\\/\303\251", false);
	add_row(&buf, "second row", false);
	blobmsg_close_array(&buf, array);
	compare(buf.head, 2);
	assert(!format_log_reply(buf.head, 1, LOG_BLOB_BYTES, LOG_JSON_BYTES));
	assert(!format_log_reply(buf.head, 0, LOG_BLOB_BYTES, LOG_JSON_BYTES));

	assert(!blob_buf_init(&buf, 0));
	array = blobmsg_open_array(&buf, "log");
	assert(array);
	add_row(&buf, "duplicate field", true);
	blobmsg_close_array(&buf, array);
	assert(!format_log_reply(buf.head, 50, LOG_BLOB_BYTES, LOG_JSON_BYTES));

	assert(!blob_buf_init(&buf, 0));
	array = blobmsg_open_array(&buf, "log");
	assert(array);
	void *row = blobmsg_open_table(&buf, NULL);
	assert(row);
	assert(!blobmsg_add_string(&buf, "msg", "row missing its time"));
	assert(!blobmsg_add_u32(&buf, "id", 0));
	assert(!blobmsg_add_u32(&buf, "priority", 4));
	assert(!blobmsg_add_u32(&buf, "source", 0));
	blobmsg_close_table(&buf, row);
	blobmsg_close_array(&buf, array);
	assert(!format_log_reply(buf.head, 50, LOG_BLOB_BYTES, LOG_JSON_BYTES));

	assert(!blob_buf_init(&buf, 0));
	array = blobmsg_open_array(&buf, "log");
	assert(array);
	blobmsg_close_array(&buf, array);
	assert(!blobmsg_add_u32(&buf, "extra", 1));
	assert(!format_log_reply(buf.head, 50, LOG_BLOB_BYTES, LOG_JSON_BYTES));
	const unsigned int windows[] = { 50, 500, 2000 };
	for (size_t i = 0; i < sizeof(windows) / sizeof(windows[0]); i++) {
		assert(!blob_buf_init(&buf, 0));
		array = blobmsg_open_array(&buf, "log");
		assert(array);
		for (unsigned int j = 0; j < windows[i]; j++)
			add_row(&buf, "fw4: known fixture IN=wan OUT= SRC=192.0.2.1 DST=198.51.100.1 PROTO=TCP", false);
		blobmsg_close_array(&buf, array);
		compare(buf.head, windows[i]);
	}
	blob_buf_free(&buf);
	puts("PASS stock pretty JSON, empty and short replies, exact caps, invalid shapes and 50/500/2000 rows");
}
