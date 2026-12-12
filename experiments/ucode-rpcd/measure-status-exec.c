// SPDX-License-Identifier: Apache-2.0
// Linux measurement tool for the logging-status experiment. Not shipped.
#define _GNU_SOURCE
#include <errno.h>
#include <stdio.h>
#include <sys/resource.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

int main(int argc, char **argv)
{
	struct timespec start, end;
	struct rusage usage;
	int status;
	pid_t child, waited;

	if (argc < 2) {
		fprintf(stderr, "usage: %s command [args...]\n", argv[0]);
		return 2;
	}
	if (clock_gettime(CLOCK_MONOTONIC, &start) < 0) {
		perror("clock_gettime");
		return 2;
	}
	child = fork();
	if (child < 0) {
		perror("fork");
		return 2;
	}
	if (child == 0) {
		execvp(argv[1], &argv[1]);
		perror(argv[1]);
		_exit(127);
	}

	do {
		waited = wait4(child, &status, 0, &usage);
	} while (waited < 0 && errno == EINTR);
	if (waited < 0) {
		perror("wait4");
		return 2;
	}
	if (clock_gettime(CLOCK_MONOTONIC, &end) < 0) {
		perror("clock_gettime");
		return 2;
	}

	double elapsed_ms = (end.tv_sec - start.tv_sec) * 1000.0
	                  + (end.tv_nsec - start.tv_nsec) / 1000000.0;
	int code = WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
	fprintf(stderr, "elapsed_ms=%.3f maxrss_kib=%ld exit_code=%d\n",
	        elapsed_ms, usage.ru_maxrss, code);
	return code;
}
