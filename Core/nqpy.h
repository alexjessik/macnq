/* Public CI stub: declarations only (the real header and engine are not in this tree). */
#ifndef NQPY_H
#define NQPY_H
#include <stdint.h>

int  nqpy_open(const char *path);
int  nqpy_ready(void);
void nqpy_close(void);
int  nqpy_syllable_count(void);

void nqpy_set_scheme(int scheme);
int  nqpy_scheme(void);
int  nqpy_scheme_count(void);
const char *nqpy_scheme_name(int scheme);
int  nqpy_scheme_semicolon(int scheme);

void nqpy_set_fuzzy(uint32_t mask);
uint32_t nqpy_fuzzy(void);

void nqpy_set_bigram(int on);
int  nqpy_bigram_pairs(void);

#define NQPY_MAX 512
int  nqpy_query(const char *keys, int len);
int  nqpy_cand(int i, uint16_t *buf, int cap);
int  nqpy_cand_used(int i);
int  nqpy_cand_py(int i, char *buf, int cap);
int  nqpy_cand_flags(int i);

int  nqpy_t9_query(const char *digits, int nd, const char *pinned, int np);

int  nqpy_t9_syllables(const char *digits, int nd);
int  nqpy_t9_syllable(int i, char *buf, int cap);

int  nqpy_preedit(char *buf, int cap);

int  nqpy_assoc(const uint16_t *head, int hl);
int  nqpy_assoc_word(int i, uint16_t *buf, int cap);

int  nqpy_user_load(const char *path);
int  nqpy_user_save(void);

int  nqpy_user_learn(const char *py, const uint16_t *w, int wl);
int  nqpy_learn_cand(int i);
int  nqpy_user_forget(const uint16_t *w, int wl);

int  nqpy_pick(int i);
int  nqpy_pick_word(const uint16_t *w, int wl);
int  nqpy_pick_count(void);
int  nqpy_user_count(void);
void nqpy_user_clear(void);

int  nqpy_manual_add(const uint16_t *w, int wl, const char *py, const char *code);
int  nqpy_manual_count(void);
int  nqpy_manual_get(int i, uint16_t *w, int wcap, char *py, int pcap, char *code, int ccap);
int  nqpy_manual_del(int i);

int  nqpy_word_py(const uint16_t *w, int wl, char *buf, int cap);

int  nqpy_char_pys(const uint16_t *ch, int cl, char *buf, int cap);
#endif
