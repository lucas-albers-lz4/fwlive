// SPDX-License-Identifier: Apache-2.0
// Disposable-guest procfs observer; no signals are sent to observed processes.
#define _POSIX_C_SOURCE 200809L
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define MAX_PROCESSES 8192
#define INTERVAL_NS 2000000L
struct process { pid_t pid, ppid; unsigned long long start; int selected; };
static struct process processes[MAX_PROCESSES];
static volatile sig_atomic_t stopping;
static void stop(int signal_number) { (void)signal_number; stopping = 1; }

static int number(const char *s, pid_t *out)
{
	unsigned long n = 0;
	if (!*s) return 0;
	for (; *s; s++) {
		if (!isdigit((unsigned char)*s) || n > (INT_MAX - (unsigned)(*s - '0')) / 10)
			return 0;
		n = n * 10 + (unsigned)(*s - '0');
	}
	if (n <= 1) return 0;
	*out = (pid_t)n;
	return 1;
}

enum process_state { STAT_ERROR, LIVE, ZOMBIE, MISSING };
static enum process_state process_stat(pid_t pid, pid_t *parent, unsigned long long *start)
{
	char path[64], buf[4096], *p, *save, *token;
	if (snprintf(path, sizeof(path), "/proc/%ld/stat", (long)pid) >= (int)sizeof(path)) return STAT_ERROR;
	FILE *f = fopen(path, "r");
	if (!f) return errno == ENOENT || errno == ESRCH ? MISSING : STAT_ERROR;
	int ok = fgets(buf, sizeof(buf), f) != NULL && !ferror(f);
	fclose(f);
	if (!ok || !(p = strrchr(buf, ')')) || p[1] != ' ') return STAT_ERROR;
	p += 2;
	enum process_state state = LIVE;
	for (int field = 3; field <= 22; field++) {
		token = strtok_r(field == 3 ? p : NULL, " ", &save);
		if (!token) return STAT_ERROR;
		if (field == 3) {
			if (token[1]) return STAT_ERROR;
			if (*token == 'Z') state = ZOMBIE;
		}
		if (field == 4) {
			char *end;
			errno = 0;
			long v = strtol(token, &end, 10);
			if (errno || *end || v < 0 || v > INT_MAX) return STAT_ERROR;
			*parent = (pid_t)v;
		}
		if (field == 22) {
			char *end;
			errno = 0;
			*start = strtoull(token, &end, 10);
			if (errno || !isdigit((unsigned char)*token) || (*end && *end != '\n')) return STAT_ERROR;
		}
	}
	return state;
}

// A missing stat file alone does not prove the process disappeared.
static int pid_gone(pid_t pid)
{
	char path[64];
	struct stat info;
	if (snprintf(path, sizeof(path), "/proc/%ld", (long)pid) >= (int)sizeof(path)) return 0;
	return stat(path, &info) < 0 && errno == ENOENT;
}

static int compare_pid(const void *a, const void *b)
{
	const struct process *left = a, *right = b;
	return (left->pid > right->pid) - (left->pid < right->pid);
}

static struct process *find_pid(size_t count, pid_t pid)
{
	struct process key = { .pid = pid };
	return bsearch(&key, processes, count, sizeof(processes[0]), compare_pid);
}

struct memory { unsigned long long rss, anon, hwm; };
enum memory_state { MEMORY_ERROR, INCOMPLETE, COMPLETE };
static enum memory_state process_memory(pid_t pid, struct memory *memory)
{
	char path[64], line[256];
	if (snprintf(path, sizeof(path), "/proc/%ld/status", (long)pid) >= (int)sizeof(path)) return MEMORY_ERROR;
	FILE *f = fopen(path, "r");
	if (!f) return errno == ENOENT || errno == ESRCH ? INCOMPLETE : MEMORY_ERROR;
	int fields = 0;
	memset(memory, 0, sizeof(*memory));
	while (fgets(line, sizeof(line), f)) {
		unsigned long long value;
		if (sscanf(line, "VmRSS: %llu kB", &value) == 1) { memory->rss = value; fields |= 1; }
		else if (sscanf(line, "RssAnon: %llu kB", &value) == 1) { memory->anon = value; fields |= 2; }
		else if (sscanf(line, "VmHWM: %llu kB", &value) == 1) { memory->hwm = value; fields |= 4; }
	}
	int failed = ferror(f);
	fclose(f);
	if (failed) return MEMORY_ERROR;
	return fields == 7 ? COMPLETE : INCOMPLETE;
}

static int system_shmem(unsigned long long *shmem)
{
	FILE *file = fopen("/proc/meminfo", "r");
	if (!file)
		return 0;
	char line[256];
	int found = 0;
	while (fgets(line, sizeof(line), file)) {
		if (sscanf(line, "Shmem: %llu kB", shmem) == 1) {
			found = 1;
			break;
		}
	}
	fclose(file);
	return found;
}

struct sample {
	unsigned long long rss, anon, shmem;
	unsigned long long rpcd_rss, logd_rss, rpcd_hwm, logd_hwm;
	unsigned int workers;
	int partial, unexplained, direct_exit, helper_exit;
};

// Each counter counts scans, not processes. A scan can contain both
// exit roles and is unexplained if even one failed check lacks proof.
struct partial_counts { unsigned long long total, unexplained, direct_exit, helper_exit; };
static void count_partial(struct partial_counts *counts, const struct sample *s)
{
	counts->total += s->partial;
	counts->unexplained += s->unexplained;
	counts->direct_exit += s->direct_exit;
	counts->helper_exit += s->helper_exit;
}

static int sample(pid_t rpcd, unsigned long long rpcd_start, pid_t logd,
	unsigned long long logd_start, struct sample *result)
{
	DIR *dir = opendir("/proc");
	if (!dir) return 0;
	struct dirent *entry;
	size_t count = 0;
	int overflow = 0;
	while ((entry = readdir(dir))) {
		pid_t pid, ppid;
		unsigned long long start;
		if (!number(entry->d_name, &pid) || process_stat(pid, &ppid, &start) != LIVE) continue;
		if (count == MAX_PROCESSES) { overflow = 1; break; }
		processes[count++] = (struct process){ pid, ppid, start, 0 };
	}
	closedir(dir);
	if (overflow) return 0;
	qsort(processes, count, sizeof(processes[0]), compare_pid);
	struct process *root = find_pid(count, rpcd), *log = find_pid(count, logd);
	if (!root || root->start != rpcd_start || !log || log->start != logd_start) return 0;
	root->selected = 1;
	for (size_t i = 0; i < count; i++) {
		struct process *ancestor = &processes[i];
		for (size_t depth = 0; depth < count && ancestor && !ancestor->selected; depth++)
			ancestor = find_pid(count, ancestor->ppid);
		if (ancestor && ancestor->selected) processes[i].selected = 1;
	}
	memset(result, 0, sizeof(*result));
	for (size_t i = 0; i < count; i++) {
		struct process *proc = &processes[i];
		if (!proc->selected && proc != log) continue;
		struct memory m;
		pid_t ppid;
		unsigned long long now;
		enum memory_state memory = process_memory(proc->pid, &m);
		// Recheck even after missing status fields. Only a matching zombie
		// or a vanished PID can explain a partial read. Never retry the RSS.
		enum process_state state = process_stat(proc->pid, &ppid, &now);
		int same = (state == LIVE || state == ZOMBIE) && now == proc->start && ppid == proc->ppid;
		if (memory != COMPLETE || state != LIVE || !same) {
			if (proc == root || proc == log) return 0;
			result->partial = 1;
			if (memory == MEMORY_ERROR || !((state == ZOMBIE && same) ||
			    (state == MISSING && pid_gone(proc->pid))))
				result->unexplained = 1;
			else if (proc->ppid == rpcd)
				result->direct_exit = 1;
			else
				result->helper_exit = 1;
			continue;
		}
		// Every accepted worker spans the gap between the initial scan and
		// these identity checks. Count only that overlapping set.
		if (proc->selected && proc->ppid == rpcd) result->workers++;
		result->rss += m.rss;
		result->anon += m.anon;
		if (proc == root) { result->rpcd_hwm = m.hwm; result->rpcd_rss = m.rss; }
		if (proc == log) { result->logd_hwm = m.hwm; result->logd_rss = m.rss; }
	}
	return system_shmem(&result->shmem);
}

// One FIFO per batch in the private work directory. Each waiter opens
// both ends so neither startup nor cancellation requires a blocking open.
// The controller writes two tokens together. Each client consumes one.
static int wait_gate(const char *gate, const char *ready)
{
	if (mkfifo(gate, 0600) && errno != EEXIST) return 1;
	int fd = open(gate, O_RDWR | O_NONBLOCK | O_NOFOLLOW);
	struct stat info;
	if (fd < 0 || fstat(fd, &info) || !S_ISFIFO(info.st_mode)) return 1;
	int marker = open(ready, O_CREAT | O_EXCL | O_WRONLY, 0600);
	if (marker < 0 || close(marker)) return 1;
	struct pollfd watch = { .fd = fd, .events = POLLIN };
	char token;
	return poll(&watch, 1, 6000) == 1 && watch.revents == POLLIN &&
		read(fd, &token, 1) == 1 && token == 'G' ? 0 : 1;
}

int main(int argc, char **argv)
{
	if (argc == 4 && !strcmp(argv[1], "--wait-gate")) return wait_gate(argv[2], argv[3]);
	pid_t rpcd, logd, parent;
	unsigned long long rpcd_start, logd_start;
	if (argc != 3 || !number(argv[1], &rpcd) || !number(argv[2], &logd) || rpcd == logd ||
	    process_stat(rpcd, &parent, &rpcd_start) != LIVE || process_stat(logd, &parent, &logd_start) != LIVE) {
		fprintf(stderr, "usage: %s RPCD_PID LOGD_PID (distinct live PIDs)\n", argv[0]);
		return 2;
	}
	struct sigaction action;
	memset(&action, 0, sizeof(action));
	action.sa_handler = stop;
	sigemptyset(&action.sa_mask);
	if (sigaction(SIGTERM, &action, NULL) || sigaction(SIGINT, &action, NULL)) return 1;
	struct sample current;
	if (!sample(rpcd, rpcd_start, logd, logd_start, &current)) {
		fprintf(stderr, "initial procfs sample unavailable\n");
		return 1;
	}
	unsigned long long samples = 1, worker_samples = current.workers > 0;
	struct partial_counts counts = { 0 };
	count_partial(&counts, &current);
	unsigned long long initial_rss = current.rss, initial_anon = current.anon;
	unsigned long long peak_rss = initial_rss, peak_anon = initial_anon;
	unsigned long long overlap_rss = initial_rss, overlap_anon = initial_anon;
	unsigned long long initial_shmem = current.shmem, peak_shmem = current.shmem;
	unsigned long long rpcd_hwm = current.rpcd_hwm, logd_hwm = current.logd_hwm;
	unsigned long long rpcd_idle = current.rpcd_rss, logd_idle = current.logd_rss;
	unsigned long long rpcd_peak = rpcd_idle, logd_peak = logd_idle;
	unsigned int initial_workers = current.workers, max_workers = current.workers;
	int initial_partial = current.partial;
	printf("READY\n");
	fflush(stdout);
	int failed = 0;
	while (!stopping) {
		struct timespec delay = { 0, INTERVAL_NS };
		while (nanosleep(&delay, &delay) && errno == EINTR && !stopping) {}
		if (stopping) break;
		if (!sample(rpcd, rpcd_start, logd, logd_start, &current)) { failed = 1; break; }
		samples++;
		worker_samples += current.workers > 0;
		count_partial(&counts, &current);
		if (current.rss > peak_rss) peak_rss = current.rss;
		if (current.anon > peak_anon) peak_anon = current.anon;
		if (current.shmem > peak_shmem) peak_shmem = current.shmem;
		if (current.workers > max_workers) {
			max_workers = current.workers;
			overlap_rss = current.rss;
			overlap_anon = current.anon;
		} else if (current.workers == max_workers) {
			if (current.rss > overlap_rss) overlap_rss = current.rss;
			if (current.anon > overlap_anon) overlap_anon = current.anon;
		}
		if (current.rpcd_rss > rpcd_peak) rpcd_peak = current.rpcd_rss;
		if (current.logd_rss > logd_peak) logd_peak = current.logd_rss;
		if (current.rpcd_hwm > rpcd_hwm) rpcd_hwm = current.rpcd_hwm;
		if (current.logd_hwm > logd_hwm) logd_hwm = current.logd_hwm;
	}
	printf("RESULT samples=%llu worker_samples=%llu initial_workers=%u max_workers=%u "
		"partial_samples=%llu initial_partial=%d initial_anon_kb=%llu initial_rss_kb=%llu "
		"peak_anon_kb=%llu peak_rss_kb=%llu overlap_anon_kb=%llu overlap_rss_kb=%llu "
		"initial_shmem_kb=%llu peak_shmem_kb=%llu "
		"rpcd_idle_rss_kb=%llu rpcd_peak_rss_kb=%llu rpcd_delta_rss_kb=%llu "
		"logd_idle_rss_kb=%llu logd_peak_rss_kb=%llu logd_delta_rss_kb=%llu "
		"rpcd_hwm_kb=%llu logd_hwm_kb=%llu "
		"exit_only_samples=%llu unexplained_samples=%llu direct_exit_samples=%llu helper_exit_samples=%llu "
		"sample_failed=%d\n",
		samples, worker_samples, initial_workers, max_workers, counts.total, initial_partial,
		initial_anon, initial_rss, peak_anon, peak_rss, overlap_anon, overlap_rss, initial_shmem, peak_shmem,
		rpcd_idle, rpcd_peak, rpcd_peak - rpcd_idle, logd_idle, logd_peak,
		logd_peak - logd_idle, rpcd_hwm, logd_hwm, counts.total - counts.unexplained, counts.unexplained,
		counts.direct_exit, counts.helper_exit, failed);
	return failed ? 1 : 0;
}
