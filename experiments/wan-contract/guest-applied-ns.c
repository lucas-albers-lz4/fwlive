// SPDX-License-Identifier: Apache-2.0
// Fixed lab launcher, invoked only as PID 1 by the disposable namespace reader.
#define _GNU_SOURCE
#include <sched.h>
#include <stdio.h>
#include <string.h>
#include <sys/mount.h>
#include <unistd.h>
int main(int argc, char **argv)
{
	if (argc != 3 || strcmp(argv[1], "list") || strcmp(argv[2], "ruleset")) return 2;
	if (unshare(CLONE_NEWNS | CLONE_NEWNET) < 0) { perror("unshare"); return 1; }
	if (mount(NULL, "/", NULL, MS_REC | MS_PRIVATE, NULL) < 0) { perror("private mount"); return 1; }
	execl("/bin/sh", "sh", "/tmp/fw1505-rpc/guest-applied-worker.sh", (char *)NULL);
	perror("exec");
	return 1;
}
