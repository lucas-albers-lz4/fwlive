// SPDX-License-Identifier: Apache-2.0
// Experimental fixed-operation supervisor; not installed by the package.
#define _GNU_SOURCE
#include <sys/types.h>
#include <sys/wait.h>
#include <sys/prctl.h>
#include <poll.h>
#include <signal.h>
#include <unistd.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

#ifndef NFT_PATH
#define NFT_PATH "/usr/sbin/nft"
#endif
#ifndef DEADLINE_MS
#define DEADLINE_MS 5000
#endif
#define OUTPUT_MAX (4 * 1024 * 1024)

static int64_t now_ms(void) {
	struct timespec ts;
	if (clock_gettime(CLOCK_MONOTONIC, &ts)) return -1;
	return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

static int guard(int owner_fd) {
	int output[2], status = 0, eof = 0, reaped = 0, failed = 0;
	pid_t child;
	size_t used = 0;
	char *data = malloc(OUTPUT_MAX + 1);
	int64_t start = now_ms();
	if (!data || start < 0 || pipe2(output, O_CLOEXEC)) return 1;
	pid_t guardian = getpid();
	child = fork();
	if (child < 0) return 1;
	if (!child) {
		close(owner_fd);
		close(output[0]);
		if (setpgid(0, 0) || prctl(PR_SET_PDEATHSIG, SIGKILL) || getppid() != guardian ||
		    dup2(output[1], STDOUT_FILENO) < 0) _exit(127);
		close(output[1]);
		execl(NFT_PATH, NFT_PATH, "list", "ruleset", (char *)NULL);
		_exit(127);
	}
	close(output[1]);
	if (setpgid(child, child) && errno != EACCES && errno != ESRCH) failed = 1;
	if (fcntl(output[0], F_SETFL, O_NONBLOCK) < 0) failed = 1;
	while (!failed && (!eof || !reaped)) {
		int64_t now = now_ms();
		if (now < 0 || now - start >= DEADLINE_MS) { failed = 1; break; }
		struct pollfd fds[] = {{ owner_fd, POLLIN | POLLHUP, 0 }, { eof ? -1 : output[0], POLLIN | POLLHUP, 0 }};
		int remaining = (int)(DEADLINE_MS - (now - start));
		int n = poll(fds, 2, eof && remaining > 50 ? 50 : remaining);
		if (n < 0) { if (errno == EINTR) continue; failed = 1; break; }
		if (fds[0].revents) { failed = 1; break; }
		if (fds[1].revents & (POLLIN | POLLHUP)) {
			ssize_t nr = read(output[0], data + used, OUTPUT_MAX + 1 - used);
			if (nr > 0) { used += (size_t)nr; if (used > OUTPUT_MAX) failed = 1; }
			else if (!nr) eof = 1;
			else if (errno != EAGAIN && errno != EINTR) failed = 1;
		}
		if (fds[1].revents & (POLLERR | POLLNVAL)) failed = 1;
		if (!reaped) {
			siginfo_t si = {0};
			if (waitid(P_PID, child, &si, WEXITED | WNOHANG | WNOWAIT)) {
				if (errno != EINTR) failed = 1;
			} else if (si.si_pid == child) reaped = 1;
		}
	}
	// Always end the group, including descendants after the leader exited.
	kill(-child, SIGKILL);
	while (waitpid(child, &status, 0) < 0 && errno == EINTR) {}
	close(output[0]);
	if (failed || !WIFEXITED(status) || WEXITSTATUS(status)) { close(owner_fd); free(data); return 1; }
	int flags = fcntl(STDOUT_FILENO, F_GETFL);
	if (flags < 0 || fcntl(STDOUT_FILENO, F_SETFL, flags | O_NONBLOCK) < 0) {
		close(owner_fd); free(data); return 1;
	}
	signal(SIGPIPE, SIG_IGN);
	for (size_t offset = 0; offset < used;) {
		int64_t now = now_ms();
		if (now < 0 || now - start >= DEADLINE_MS) { close(owner_fd); free(data); return 1; }
		struct pollfd fds[] = {{ owner_fd, POLLIN | POLLHUP, 0 }, { STDOUT_FILENO, POLLOUT, 0 }};
		int n = poll(fds, 2, (int)(DEADLINE_MS - (now - start)));
		if (n < 0) { if (errno == EINTR) continue; close(owner_fd); free(data); return 1; }
		if (fds[0].revents || (fds[1].revents & (POLLERR | POLLHUP | POLLNVAL))) {
			close(owner_fd); free(data); return 1;
		}
		if (!(fds[1].revents & POLLOUT)) continue;
		ssize_t nwrite = write(STDOUT_FILENO, data + offset, used - offset);
		if (nwrite < 0) { if (errno == EINTR || errno == EAGAIN) continue; close(owner_fd); free(data); return 1; }
		if (!nwrite) { close(owner_fd); free(data); return 1; }
		offset += (size_t)nwrite;
	}
	close(owner_fd);
	free(data);
	return 0;
}

int main(int argc, char **argv) {
	(void)argv;
	if (argc != 1) return 2;
	pid_t owner = getppid();
	if (owner <= 1 || prctl(PR_SET_PDEATHSIG, SIGKILL) || getppid() != owner) return 1;
	int life[2];
	if (pipe2(life, O_CLOEXEC)) return 1;
	pid_t guardian = fork();
	if (guardian < 0) return 1;
	if (!guardian) { close(life[1]); _exit(guard(life[0])); }
	close(life[0]);
	int status;
	while (waitpid(guardian, &status, 0) < 0) if (errno != EINTR) return 1;
	close(life[1]);
	return WIFEXITED(status) ? WEXITSTATUS(status) : 1;
}
