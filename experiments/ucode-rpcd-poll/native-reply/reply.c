/* SPDX-License-Identifier: Apache-2.0 */
#include <inttypes.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <libubox/blobmsg_json.h>
#include "reply.h"

static const struct blobmsg_policy fields[] = {
	{ "msg", BLOBMSG_TYPE_STRING },
	{ "id", BLOBMSG_TYPE_INT32 },
	{ "priority", BLOBMSG_TYPE_INT32 },
	{ "source", BLOBMSG_TYPE_INT32 },
	{ "time", BLOBMSG_TYPE_INT64 },
};
#define FIELD_COUNT (sizeof(fields) / sizeof(fields[0]))

static bool name_is(const struct blob_attr *attr, const char *name)
{
	const struct blobmsg_hdr *header = blob_data(attr);
	size_t length = strlen(name);
	return blob_is_extended(attr) && blobmsg_namelen(header) == length &&
	       !memcmp(blobmsg_name(attr), name, length);
}

/* Match the pinned pretty formatter's string size without allocating JSON. */
static size_t quoted_size(const unsigned char *message, size_t size)
{
	size_t bytes = 2;
	for (size_t i = 0; i < size; i++) {
		switch (message[i]) {
		case '\b':
		case '\n':
		case '\t':
		case '\r':
		case '"':
		case '\\':
			bytes += 2;
			break;
		default:
			bytes += message[i] < ' ' ? 6 : 1;
		}
	}
	return bytes;
}

static bool value_size(struct blob_attr *attr, size_t *bytes)
{
	char number[32];
	int size;
	switch (blobmsg_type(attr)) {
	case BLOBMSG_TYPE_STRING: {
		const unsigned char *text = blobmsg_data(attr);
		size_t length = blobmsg_data_len(attr);
		if (!length || memchr(text, 0, length) != text + length - 1)
			return false;
		*bytes = quoted_size(text, length - 1);
		return true;
	}
	case BLOBMSG_TYPE_INT32:
		size = snprintf(number, sizeof(number), "%" PRId32,
				(int32_t)blobmsg_get_u32(attr));
		break;
	case BLOBMSG_TYPE_INT64:
		size = snprintf(number, sizeof(number), "%" PRId64,
				(int64_t)blobmsg_get_u64(attr));
		break;
	default:
		return false;
	}
	if (size < 0 || (size_t)size >= sizeof(number))
		return false;
	*bytes = (size_t)size;
	return true;
}

static bool row_size(struct blob_attr *row, size_t *bytes)
{
	struct blob_attr *attr = NULL;
	size_t remaining = 0;
	unsigned int seen = 0;
	*bytes = sizeof("{\n\t\t\t\n\t\t}") - 1;
	blobmsg_for_each_attr(attr, row, remaining) {
		if (!blobmsg_check_attr_len(attr, true, remaining))
			return false;
		size_t index;
		for (index = 0; index < FIELD_COUNT; index++)
			if (name_is(attr, fields[index].name))
				break;
		if (index == FIELD_COUNT || (seen & (1U << index)) ||
		    blobmsg_type(attr) != (int)fields[index].type)
			return false;
		size_t value;
		if (!value_size(attr, &value))
			return false;
		/* A name adds its quotes, colon and space. Later fields add comma and indentation. */
		*bytes += strlen(fields[index].name) + 4 + value + (seen ? 5 : 0);
		seen |= 1U << index;
	}
	return !remaining && seen == (1U << FIELD_COUNT) - 1;
}

char *format_log_reply(struct blob_attr *data, unsigned int requested,
		       size_t blob_limit, size_t json_limit)
{
	if (!data || requested < 1 || requested > LOG_MAX_ROWS ||
	    blob_raw_len(data) < sizeof(*data) || blob_pad_len(data) > blob_limit ||
	    blob_pad_len(data) > LOG_BLOB_BYTES || blob_is_extended(data))
		return NULL;

	size_t remaining = blob_len(data);
	struct blob_attr *array = blob_data(data);
	if (!blobmsg_check_attr_len(array, true, remaining) ||
	    blob_pad_len(array) != remaining || blobmsg_type(array) != BLOBMSG_TYPE_ARRAY ||
	    !name_is(array, "log"))
		return NULL;

	/* Includes the two separators of an empty array and the CLI newline. */
	size_t length = sizeof("{\n\t\"log\": [\n\t\t\n\t]\n}\n") - 1;
	if (length > json_limit)
		return NULL;
	struct blob_attr *row = NULL;
	unsigned int rows = 0;
	blobmsg_for_each_attr(row, array, remaining) {
		size_t bytes;
		if (rows >= requested || !blobmsg_check_attr_len(row, false, remaining) ||
		    !name_is(row, "") ||
		    blobmsg_type(row) != BLOBMSG_TYPE_TABLE || !row_size(row, &bytes))
			return NULL;
		if (rows++)
			bytes += sizeof(",\n\t\t") - 1;
		if (bytes > json_limit - length)
			return NULL;
		length += bytes;
	}
	if (remaining)
		return NULL;

	char *json = blobmsg_format_json_indent(data, true, 0);
	if (json && strlen(json) != length - 1) {
		free(json);
		return NULL;
	}
	return json;
}
