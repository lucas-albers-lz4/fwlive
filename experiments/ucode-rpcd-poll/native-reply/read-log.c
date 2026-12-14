/* SPDX-License-Identifier: Apache-2.0 */
#define _POSIX_C_SOURCE 200809L
#include <signal.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#include <libubus.h>
#include "reply.h"

struct capture {
	unsigned int requested;
	bool seen;
	bool rejected;
	char *json;
};

static unsigned int line_count(const char *arg)
{
	unsigned int value = 0, digits = 0;
	for (; *arg; arg++) {
		if (++digits > 4 || *arg < '0' || *arg > '9')
			return 0;
		value = value * 10 + (unsigned int)(*arg - '0');
		if (value > LOG_MAX_ROWS)
			return 0;
	}
	return value;
}

static void expired(int signum)
{
	(void)signum;
	_exit(UBUS_STATUS_TIMEOUT);
}

static bool start_deadline(void)
{
	struct sigaction action = { .sa_handler = expired };
	sigset_t mask;
	if (sigemptyset(&action.sa_mask) || sigaction(SIGALRM, &action, NULL) ||
	    sigemptyset(&mask) || sigaddset(&mask, SIGALRM) ||
	    sigprocmask(SIG_UNBLOCK, &mask, NULL) || signal(SIGPIPE, SIG_IGN) == SIG_ERR)
		return false;
	alarm(6);
	return true;
}

/* Count DATA frames even when libubus does not find UBUS_ATTR_DATA. */
static void count_data(struct ubus_request *req, int type, struct blob_attr *frame)
{
	struct capture *capture = req->priv;
	if (capture->seen || type != UBUS_MSG_DATA || !frame)
		capture->rejected = true;
	capture->seen = true;
}

static void receive_data(struct ubus_request *req, int type, struct blob_attr *data)
{
	struct capture *capture = req->priv;
	(void)type;
	if (capture->rejected)
		return;
	capture->json = format_log_reply(data, capture->requested, LOG_BLOB_BYTES, LOG_JSON_BYTES);
	if (!capture->json)
		capture->rejected = true;
}

int main(int argc, char **argv)
{
	struct capture capture = { .requested = argc == 2 ? line_count(argv[1]) : 0 };
	if (!capture.requested) {
		fprintf(stderr, "usage: %s LINES (1..2000)\n", argv[0]);
		return UBUS_STATUS_INVALID_ARGUMENT;
	}
	if (!start_deadline())
		return UBUS_STATUS_UNKNOWN_ERROR;

	struct ubus_context *ctx = ubus_connect(NULL);
	if (!ctx)
		return UBUS_STATUS_CONNECTION_FAILED;

	struct blob_buf args = { 0 };
	struct ubus_request request;
	uint32_t object = 0;
	int status = ubus_lookup_id(ctx, "log", &object);
	if (!status && !object)
		status = UBUS_STATUS_NOT_FOUND;
	if (status)
		goto out;
	if (blob_buf_init(&args, 0) || blobmsg_add_u32(&args, "lines", capture.requested) ||
	    blobmsg_add_u8(&args, "stream", 0)) {
		status = UBUS_STATUS_UNKNOWN_ERROR;
		goto out;
	}
	status = ubus_invoke_async(ctx, object, "read", args.head, &request);
	if (status)
		goto out;
	request.priv = &capture;
	request.raw_data_cb = count_data;
	request.data_cb = receive_data;
	status = ubus_complete_request(ctx, &request, 5000);

out:
	blob_buf_free(&args);
	ubus_free(ctx);
	if (!status && (!capture.seen || capture.rejected || !capture.json))
		status = UBUS_STATUS_NO_DATA;
	if (!status && (puts(capture.json) == EOF || fflush(stdout) == EOF))
		status = UBUS_STATUS_UNKNOWN_ERROR;
	free(capture.json);
	return status;
}
