/* DJGPP, one 32-bit DOS context. Use CoreMark's linux/core_portme.h for
   the 32-bit types, command-line seeds and heap allocation. */
#include <stdlib.h>
#include "coremark.h"

ee_u32 default_num_contexts = 1;

void *portable_malloc(size_t size)
{
    void *block = malloc(size);
    if (!block) {
        puts("Not enough memory for CoreMark");
        exit(1);
    }
    return block;
}

void portable_free(void *block)
{
    free(block);
}

void portable_init(core_portable *port, int *argc, char **argv)
{
    port->portable_id = 1;
}

void portable_fini(core_portable *port)
{
    port->portable_id = 0;
}

/* uclock reads the PC interval timer. Subtract before narrowing to
   CoreMark's 32-bit tick count. Calibration and reporting use libemu
   outside the timed integer workload on a 486SX. */
static uclock_t start, stop;

void start_time(void) { start = uclock(); }
void stop_time(void) { stop = uclock(); }
CORE_TICKS get_time(void) { return stop - start; }
secs_ret time_in_secs(CORE_TICKS ticks) { return (secs_ret)ticks / UCLOCKS_PER_SEC; }
