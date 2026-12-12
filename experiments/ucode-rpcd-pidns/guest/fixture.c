// SPDX-License-Identifier: Apache-2.0
// Guest-only fault fixtures. No firewall configuration changes.
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv)
{
	if (argc == 1) {
		if (fcntl(STDOUT_FILENO, F_SETPIPE_SZ, 4096) != 4096)
			return 1;
		execl("/usr/sbin/nft", "nft", "-j", "list", "ruleset", (char *)NULL);
		return 1;
	}
	if (argc != 2 || strcmp(argv[1], "sink"))
		return 1;

	// Receive only local test queries. Never send a response.
	struct sockaddr_in addr = { .sin_family = AF_INET, .sin_port = htons(53) };
	int fd = socket(AF_INET, SOCK_DGRAM, 0);
	if (fd < 0 || inet_pton(AF_INET, "127.0.0.2", &addr.sin_addr) != 1 ||
	    bind(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
		perror("loopback DNS fixture");
		return 1;
	}
	char buf[4096];
	while (recv(fd, buf, sizeof(buf), 0) > 0)
		if (puts("query") < 0 || fflush(stdout) != 0)
			return 1;
	return 1;
}
