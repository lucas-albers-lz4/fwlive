// SPDX-License-Identifier: Apache-2.0
// Disposable-guest procfs observer; no signals are sent to observed processes.
#define _POSIX_C_SOURCE 200809L
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <limits.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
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

static int process_stat(pid_t pid, pid_t *parent, unsigned long long *start)
{
	char path[64], buf[4096], *p, *save, *token;
	if (snprintf(path, sizeof(path), "/proc/%ld/stat", (long)pid) >= (int)sizeof(path)) return 0;
	FILE *f = fopen(path, "r");
	if (!f) return 0;
	int ok = fgets(buf, sizeof(buf), f) != NULL;
	fclose(f);
	if (!ok || !(p = strrchr(buf, ')')) || p[1] != ' ') return 0;
	p += 2;
	for (int field = 3; field <= 22; field++) {
		token = strtok_r(field == 3 ? p : NULL, " ", &save);
		if (!token) return 0;
		if (field == 3 && token[0] == 'Z') return 0;
		if (field == 4) {
			char *end;
			long v = strtol(token, &end, 10);
			if (*end || v < 0 || v > INT_MAX) return 0;
			*parent = (pid_t)v;
		}
		if (field == 22) {
			char *end;
			errno = 0;
			*start = strtoull(token, &end, 10);
			if (errno || (*end && *end != '\n')) return 0;
		}
	}
	return 1;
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
static int process_memory(pid_t pid, struct memory *memory)
{
	char path[64], line[256];
	if (snprintf(path, sizeof(path), "/proc/%ld/status", (long)pid) >= (int)sizeof(path)) return 0;
	FILE *f = fopen(path, "r");
	if (!f) return 0;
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
	return !failed && fields == 7;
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
	int partial;
};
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
		if (!number(entry->d_name, &pid) || !process_stat(pid, &ppid, &start)) continue;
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
		if (!process_memory(proc->pid, &m) || !process_stat(proc->pid, &ppid, &now) || now != proc->start || ppid != proc->ppid) {
			if (proc == root || proc == log) return 0;
			result->partial = 1;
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

int main(int argc, char **argv)
{
	pid_t rpcd, logd, parent;
	unsigned long long rpcd_start, logd_start;
	if (argc != 3 || !number(argv[1], &rpcd) || !number(argv[2], &logd) || rpcd == logd ||
	    !process_stat(rpcd, &parent, &rpcd_start) || !process_stat(logd, &parent, &logd_start)) {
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
	unsigned long long samples = 1, worker_samples = current.workers > 0, partial_samples = current.partial;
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
		partial_samples += current.partial;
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
		"rpcd_hwm_kb=%llu logd_hwm_kb=%llu sample_failed=%d\n",
		samples, worker_samples, initial_workers, max_workers, partial_samples, initial_partial,
		initial_anon, initial_rss, peak_anon, peak_rss, overlap_anon, overlap_rss, initial_shmem, peak_shmem,
		rpcd_idle, rpcd_peak, rpcd_peak - rpcd_idle, logd_idle, logd_peak,
		logd_peak - logd_idle, rpcd_hwm, logd_hwm, failed);
	return failed ? 1 : 0;
}
