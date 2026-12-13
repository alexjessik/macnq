/* Public CI stub: declarations only (the real header and engine are not in this tree). */
#ifndef NQMBIMPORT_H
#define NQMBIMPORT_H
#include <stdint.h>

int nq_mb_is(const void *data, uint32_t size);

int nq_mb_to_txt(const void *data, uint32_t size, uint16_t **out, uint32_t *nch, uint32_t *entries);
void nq_mb_free(void *p);
#endif
