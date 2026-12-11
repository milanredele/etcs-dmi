/*
 * A QEMU TCG plugin for the cycle estimate (ports/tms570/estimate): the
 * instructions the guest executes between marks, counted per call, and
 * for chosen calls the whole ordered stream of executed instruction
 * addresses with the data accesses of each, written as a binary file.
 *
 * A mark is a subprogram of the guest by its entry address and the
 * address its caller resumes at: it opens when the entry executes and no
 * mark is open, and closes when the resume address executes; the
 * instructions in between are the call's (the entry counted, the resume
 * address not). The marks must not nest (the replay's main calls them
 * one after the other).
 *
 * Arguments (key=value, a key may repeat):
 *   mark=<name>:<entry hex>:<resume hex>   a mark (at most 8)
 *   trace=<name>:<call>                    a call to write in full (the
 *                                          first call of a mark is 1)
 *   out=<prefix>                           <prefix>.counts, one line per
 *                                          call "<name> <call> <count>",
 *                                          <prefix>.<name>.<call>.bin
 *
 * The stream: records of two little-endian 32-bit words, (0, the
 * instruction's address) for an executed instruction, then for each of
 * its data accesses (1 + store, size in bytes << 8) and the address.
 */
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <qemu-plugin.h>

QEMU_PLUGIN_EXPORT int qemu_plugin_version = QEMU_PLUGIN_VERSION;

#define MAX_MARKS 8
#define MAX_TRACES 64

struct mark {
    char name[32];
    uint64_t entry, resume;
    unsigned long calls;
};

static struct mark marks[MAX_MARKS];
static int n_marks;
static struct { int mark; unsigned long call; } traces[MAX_TRACES];
static int n_traces;
static char prefix[1024] = "cycle_trace";

static int open_mark = -1;
static unsigned long count;
static FILE *counts;
static FILE *stream;

static void put(uint32_t a, uint32_t b)
{
    uint32_t w[2] = { a, b };
    fwrite(w, sizeof w, 1, stream);
}

static void insn_exec(unsigned int vcpu, void *udata)
{
    uint64_t pc = (uintptr_t) udata;
    (void) vcpu;
    if (open_mark < 0) {
        for (int m = 0; m < n_marks; m++) {
            if (pc == marks[m].entry) {
                open_mark = m;
                marks[m].calls++;
                count = 0;
                for (int t = 0; t < n_traces; t++) {
                    if (traces[t].mark == m && traces[t].call == marks[m].calls) {
                        char name[1200];
                        snprintf(name, sizeof name, "%s.%s.%lu.bin", prefix,
                                 marks[m].name, marks[m].calls);
                        stream = fopen(name, "wb");
                    }
                }
                break;
            }
        }
    } else if (pc == marks[open_mark].resume) {
        fprintf(counts, "%s %lu %lu\n", marks[open_mark].name,
                marks[open_mark].calls, count);
        fflush(counts);
        if (stream) {
            fclose(stream);
            stream = NULL;
        }
        open_mark = -1;
    }
    if (open_mark >= 0) {
        count++;
        if (stream) {
            put(0, (uint32_t) pc);
        }
    }
}

static void mem_access(unsigned int vcpu, qemu_plugin_meminfo_t info,
                       uint64_t vaddr, void *udata)
{
    (void) vcpu;
    (void) udata;
    if (stream) {
        uint32_t kind = 1 + (qemu_plugin_mem_is_store(info) ? 1 : 0);
        uint32_t size = 1u << qemu_plugin_mem_size_shift(info);
        put(kind | (size << 8), (uint32_t) vaddr);
    }
}

static void tb_trans(struct qemu_plugin_tb *tb, void *udata)
{
    size_t n = qemu_plugin_tb_n_insns(tb);
    (void) udata;
    for (size_t i = 0; i < n; i++) {
        struct qemu_plugin_insn *insn = qemu_plugin_tb_get_insn(tb, i);
        void *pc = (void *) (uintptr_t) qemu_plugin_insn_vaddr(insn);
        qemu_plugin_register_vcpu_insn_exec_cb(insn, insn_exec,
                                               QEMU_PLUGIN_CB_NO_REGS, pc);
        qemu_plugin_register_vcpu_mem_cb(insn, mem_access,
                                         QEMU_PLUGIN_CB_NO_REGS,
                                         QEMU_PLUGIN_MEM_RW, NULL);
    }
}

static void at_exit(void *p)
{
    (void) p;
    if (stream) {
        fclose(stream);
    }
    if (counts) {
        fclose(counts);
    }
}

static int find_mark(const char *name, size_t len)
{
    for (int m = 0; m < n_marks; m++) {
        if (strlen(marks[m].name) == len && strncmp(marks[m].name, name, len) == 0) {
            return m;
        }
    }
    return -1;
}

QEMU_PLUGIN_EXPORT int qemu_plugin_install(qemu_plugin_id_t id,
                                           const qemu_info_t *info,
                                           int argc, char **argv)
{
    (void) info;
    for (int i = 0; i < argc; i++) {
        char *a = argv[i];
        if (strncmp(a, "mark=", 5) == 0 && n_marks < MAX_MARKS) {
            char *c1 = strchr(a + 5, ':');
            char *c2 = c1 ? strchr(c1 + 1, ':') : NULL;
            size_t len = c1 ? (size_t) (c1 - (a + 5)) : 0;
            if (!c2 || len == 0 || len >= sizeof marks[0].name) {
                fprintf(stderr, "cycle_trace: bad %s\n", a);
                return -1;
            }
            memcpy(marks[n_marks].name, a + 5, len);
            marks[n_marks].entry = strtoull(c1 + 1, NULL, 16);
            marks[n_marks].resume = strtoull(c2 + 1, NULL, 16);
            n_marks++;
        } else if (strncmp(a, "trace=", 6) == 0 && n_traces < MAX_TRACES) {
            char *c = strchr(a + 6, ':');
            int m = c ? find_mark(a + 6, (size_t) (c - (a + 6))) : -1;
            if (m < 0) {
                fprintf(stderr, "cycle_trace: %s names no mark given before\n", a);
                return -1;
            }
            traces[n_traces].mark = m;
            traces[n_traces].call = strtoul(c + 1, NULL, 10);
            n_traces++;
        } else if (strncmp(a, "out=", 4) == 0) {
            snprintf(prefix, sizeof prefix, "%s", a + 4);
        } else {
            fprintf(stderr, "cycle_trace: unknown argument %s\n", a);
            return -1;
        }
    }
    char name[1200];
    snprintf(name, sizeof name, "%s.counts", prefix);
    counts = fopen(name, "w");
    if (!counts) {
        return -1;
    }
    qemu_plugin_register_vcpu_tb_trans_cb(id, tb_trans, NULL);
    qemu_plugin_register_atexit_cb(id, at_exit, NULL);
    return 0;
}
