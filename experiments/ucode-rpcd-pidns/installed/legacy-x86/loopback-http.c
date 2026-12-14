#include <arpa/inet.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

static int write_all(int fd, const unsigned char *buf, size_t size)
{
    while (size) {
        ssize_t written = write(fd, buf, size);
        if (written < 0 && errno == EINTR)
            continue;
        if (written <= 0)
            return 0;
        buf += written;
        size -= written;
    }
    return 1;
}

int main(int argc, char **argv)
{
    if (argc != 2 || argv[1][0] < '1' || argv[1][0] > '8' || argv[1][1]) return 2;
    unsigned char request[4096], response[4096];
    size_t length = fread(request, 1, sizeof(request), stdin);
    if (!feof(stdin) || ferror(stdin) || !length)
        return 2;

    int fd = socket(AF_INET, SOCK_STREAM, 0);
    struct timeval timeout = { .tv_sec = argv[1][0] - '0' };
    struct sockaddr_in addr = {
        .sin_family = AF_INET,
        .sin_port = htons(80),
        .sin_addr.s_addr = htonl(INADDR_LOOPBACK),
    };
    if (fd < 0 || setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout)) ||
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout)) ||
        connect(fd, (struct sockaddr *)&addr, sizeof(addr)) || !write_all(fd, request, length))
        return 1;

    size_t received = 0;
    ssize_t count;
    while ((count = read(fd, response, sizeof(response))) > 0) {
        received += count;
        if (received > 1024 * 1024 || !write_all(STDOUT_FILENO, response, count))
            return 1;
    }
    return count || !received;
}
