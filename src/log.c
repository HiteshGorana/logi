#include "log.h"

#include <pthread.h>
#include <stdbool.h>
#include <stdio.h>
#include <time.h>
#include <unistd.h>

static pthread_mutex_t g_log_lock = PTHREAD_MUTEX_INITIALIZER;
static log_level_t g_min_level = LOG_INFO;

void log_set_level(log_level_t lvl) {
    g_min_level = lvl;
}

void log_msg(log_level_t lvl, const char *subsys, const char *fmt, ...) {
    if (lvl < g_min_level) return;

    FILE *out = (lvl >= LOG_WARN) ? stderr : stdout;
    bool color = isatty(fileno(out)) != 0;

    time_t now = time(NULL);
    struct tm t;
    localtime_r(&now, &t);

    const char *lvl_str = "INFO ";
    const char *lvl_col = "\x1b[32m";
    switch (lvl) {
        case LOG_DEBUG: lvl_str = "DEBUG"; lvl_col = "\x1b[90m"; break;
        case LOG_INFO:  lvl_str = "INFO "; lvl_col = "\x1b[32m"; break;
        case LOG_WARN:  lvl_str = "WARN "; lvl_col = "\x1b[33m"; break;
        case LOG_ERROR: lvl_str = "ERROR"; lvl_col = "\x1b[31m"; break;
    }

    pthread_mutex_lock(&g_log_lock);
    if (color) {
        fprintf(out, "\x1b[90m%02d:%02d:%02d\x1b[0m %s%s\x1b[0m \x1b[36m[%-8s]\x1b[0m ",
                t.tm_hour, t.tm_min, t.tm_sec, lvl_col, lvl_str, subsys ? subsys : "logid");
    } else {
        fprintf(out, "%02d:%02d:%02d %s [%-8s] ",
                t.tm_hour, t.tm_min, t.tm_sec, lvl_str, subsys ? subsys : "logid");
    }

    va_list ap;
    va_start(ap, fmt);
    vfprintf(out, fmt, ap);
    va_end(ap);

    fputc('\n', out);
    fflush(out);
    pthread_mutex_unlock(&g_log_lock);
}
