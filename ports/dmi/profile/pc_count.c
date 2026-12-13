/*
 * A QEMU TCG plugin for ports/dmi/profile.sh: the instructions executed
 * per address between two marks of the program, written as lines
 * "address count" (hexadecimal, decimal) at the emulator's exit.
 *
 *   -plugin pc_count.so,start=<hex>,stop=<hex>,out=<file>
 *
 * Counting begins when the instruction at start is executed (the entry of
 * the subprogram profiled) and ends at the instruction at stop (the
 * caller's return address); the instruction at stop is not counted. A
 * second entry after the stop counts again, into the same table.
 */
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <glib.h>
#include <qemu-plugin.h>

QEMU_PLUGIN_EXPORT int qemu_plugin_version = QEMU_PLUGIN_VERSION;

struct counter {
    uint64_t pc;
    uint64_t count;
};

static GHashTable *table;
static uint64_t start_pc, stop_pc;
static int counting;
static char out_name[1024] = "pc_count.txt";

static void insn_exec(unsigned int vcpu, void *udata)
{
    struct counter *c = udata;
    (void) vcpu;
    if (c->pc == start_pc) {
        counting = 1;
    } else if (c->pc == stop_pc) {
        counting = 0;
    }
    if (counting) {
        c->count++;
    }
}

static void tb_trans(struct qemu_plugin_tb *tb, void *udata)
{
    size_t n = qemu_plugin_tb_n_insns(tb);
    (void) udata;
    for (size_t i = 0; i < n; i++) {
        struct qemu_plugin_insn *insn = qemu_plugin_tb_get_insn(tb, i);
        uint64_t pc = qemu_plugin_insn_vaddr(insn);
        struct counter *c = g_hash_table_lookup(table, &pc);
        if (c == NULL) {
            c = g_new0(struct counter, 1);
            c->pc = pc;
            g_hash_table_insert(table, &c->pc, c);
        }
        qemu_plugin_register_vcpu_insn_exec_cb(insn, insn_exec,
                                               QEMU_PLUGIN_CB_NO_REGS, c);
    }
}

static void write_one(gpointer key, gpointer value, gpointer file)
{
    struct counter *c = value;
    (void) key;
    if (c->count > 0) {
        fprintf(file, "%" PRIx64 " %" PRIu64 "\n", c->pc, c->count);
    }
}

static void at_exit(void *p)
{
    FILE *f = fopen(out_name, "w");
    (void) p;
    if (f) {
        g_hash_table_foreach(table, write_one, f);
        fclose(f);
    }
}

QEMU_PLUGIN_EXPORT int qemu_plugin_install(qemu_plugin_id_t id,
                                           const qemu_info_t *info,
                                           int argc, char **argv)
{
    (void) info;
    for (int i = 0; i < argc; i++) {
        if (strncmp(argv[i], "start=", 6) == 0) {
            start_pc = strtoull(argv[i] + 6, NULL, 16);
        } else if (strncmp(argv[i], "stop=", 5) == 0) {
            stop_pc = strtoull(argv[i] + 5, NULL, 16);
        } else if (strncmp(argv[i], "out=", 4) == 0) {
            snprintf(out_name, sizeof out_name, "%s", argv[i] + 4);
        } else {
            fprintf(stderr, "pc_count: unknown argument %s\n", argv[i]);
            return -1;
        }
    }
    if (start_pc == 0 || stop_pc == 0) {
        fprintf(stderr, "pc_count: start= and stop= are needed\n");
        return -1;
    }
    table = g_hash_table_new(g_int64_hash, g_int64_equal);
    qemu_plugin_register_vcpu_tb_trans_cb(id, tb_trans, NULL);
    qemu_plugin_register_atexit_cb(id, at_exit, NULL);
    return 0;
}
