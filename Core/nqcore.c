/* Public CI stub (2026-12-13): the real input engine is not in this tree. Every bridged function exists so the
   app and keyboard compile and run; candidates come from the tiny fake below (fixed words), nothing is real. */
#include <stdint.h>
#include <string.h>
#include "nqcore.h"
#include "nqmbimport.h"
#include "nqpy.h"
#if defined(__clang__)
#pragma clang diagnostic ignored "-Wunused-parameter"
#endif


static const uint16_t fk_words[4][3] = { {0x4F60, 0x597D, 0}, {0x4F60, 0, 0}, {0x5C3C, 0, 0}, {0x59AE, 0, 0} };
static uint16_t fk_code[32]; static int fk_len;
static uint16_t fk_res[64]; static int fk_rlen;
static int fk_n;     /* keys used by the last query */
static int fk_word(int i, uint16_t *buf, int cap) {
    if (i < 0 || i > 3) return 0;
    int n = 0; while (fk_words[i][n] && n < cap) { buf[n] = fk_words[i][n]; n++; } return n;
}
static int fk_commit(int i) {
    if (!fk_len) return 0;
    fk_rlen = fk_word(i, fk_res, 64); fk_len = 0; return 1;
}
static int fk_raw(void) {
    if (!fk_len) return 0;
    memcpy(fk_res, fk_code, sizeof(uint16_t) * fk_len); fk_rlen = fk_len; fk_len = 0; return 1;
}
static int fk_copy(const uint16_t *src, int n, uint16_t *buf, int cap) { if (n > cap) n = cap; memcpy(buf, src, sizeof(uint16_t) * n); return n; }
static int fk_ascii(const char *s, char *buf, int cap) { int n = (int)strlen(s); if (n >= cap) n = cap - 1; if (n < 0) return 0; memcpy(buf, s, n); buf[n] = 0; return n; }

int nq_open(const char * p0, const char * p1) { return 0; }
int nq_open_punct(void) { return 0; }
void nq_lstd_disable(int p0) { }
void nq_close(void) { }
void nq_set_import(const char * p0) { }
int nq_import_count(void) { return 0; }
int nq_import_mode(void) { return 0; }
int nq_max_codes(void) { return 4; }
int nq_is_key(unsigned p0) { return p0 >= 'a' && p0 <= 'z'; }
int nq_ready(void) { return 1; }
void nq_set_opt(int p0, int p1) { }
int nq_get_opt(int p0) { return 0; }
int nq_char(unsigned p0, int p1) { if (p0 >= 'A' && p0 <= 'Z') p0 += 32; if (p0 >= 'a' && p0 <= 'z' && fk_len < 31) { fk_code[fk_len++] = (uint16_t)p0; return 1; } if (p0 == ' ' && fk_len) return fk_commit(0); if (p0 >= '1' && p0 <= '4' && fk_len) return fk_commit((int)p0 - '1'); return 0; }
int nq_backspace(void) { if (!fk_len) return 0; fk_len--; return 1; }
int nq_enter(void) { return fk_raw(); }
int nq_escape(void) { if (!fk_len) return 0; fk_len = 0; return 1; }
int nq_commit_raw(void) { return fk_raw(); }
int nq_select(int p0) { return fk_commit(p0); }
int nq_move_up(int p0) { return 0; }
int nq_toggle_record(void) { return 0; }
void nq_passed(unsigned p0) { }
int nq_result(uint16_t * p0, int p1) { int n = fk_copy(fk_res, fk_rlen, p0, p1); fk_rlen = 0; return n; }
int nq_code(uint16_t * p0, int p1) { return fk_copy(fk_code, fk_len, p0, p1); }
int nq_is_locked(void) { return 0; }
int nq_is_assoc(void) { return 0; }
int nq_is_recording(void) { return 0; }
int nq_cand_count(void) { return fk_len ? 4 : 0; }
int nq_cand_word(int p0, uint16_t * p1, int p2) { return fk_len ? fk_word(p0, p1, p2) : 0; }
int nq_cand_hint(int p0, uint16_t * p1, int p2) { return 0; }
int nq_cand_is_user(int p0) { return 0; }
int nq_cand_can_move(int p0) { return 0; }
int nq_cand_is_guess(int p0) { return 0; }
int nq_guess_dict_count(void) { return 0; }
int nq_gap_at(void) { return 0; }
int nq_cand_demoted(int p0) { return 0; }
int nq_word_demoted(const uint16_t * p0, int p1) { return 0; }
int nq_lxkh_count(void) { return 0; }
int nq_take_newword(uint16_t * p0, int * p1, uint16_t * p2, int * p3) { return 0; }
int nq_user_add(const uint16_t * p0, int p1, const uint16_t * p2, int p3) { return 0; }
int nq_user_del_cand(int p0) { return 0; }
int nq_make_code(const uint16_t * p0, int p1, uint16_t * p2) { return 0; }
int nq_user_count(void) { return 0; }
int nq_py_open(const char * p0) { return 0; }
void nq_py_close(void) { }
int nq_py_search(const char * p0, int p1) { return 0; }
int nq_py_cand(int p0, uint16_t * p1, int p2) { return 0; }
int nq_py_consumed(int p0) { return 0; }
int nq_py_exact(int p0) { return 0; }
int nq_py_assoc(const uint16_t * p0, int p1) { return 0; }
int nq_py_assoc_word(int p0, uint16_t * p1, int p2) { return 0; }
int nq_word_code(const uint16_t * p0, int p1, uint16_t * p2, int p3) { return 0; }
unsigned nq_simplified_char(unsigned p0) { return p0; }
int nq_to_output(uint16_t * p0, int p1) { return p1; }
int nq_s2t_text(uint16_t * p0, int p1) { return p1; }
void nq_record_text(const uint16_t * p0, int p1) { }
int nq_guess_count(void) { return 0; }
int nq_guess_word(int p0, uint16_t * p1, int p2) { return 0; }
int nq_locked4(uint16_t * p0) { return 0; }
int nq_exact_count(const uint16_t * p0, int p1) { return 0; }
int nq_exact_word(int p0, uint16_t * p1, int p2) { return 0; }
int nq_t9w_search(const char * p0, int p1, const char * p2, int p3) { fk_n = p1; return p1 ? 4 : 0; }
int nq_t9w_cand(int p0, uint16_t * p1, int p2) { return fk_n ? fk_word(p0, p1, p2) : 0; }
int nq_t9w_cand_code(int p0, uint16_t * p1, int p2) { return 0; }
int nq_t9w_cand_flags(int p0) { return 0; }
int nq_t9w_code_count(void) { return 0; }
int nq_t9w_code(int p0, char * p1, int p2) { return 0; }
int nq_t9p_search(const char * p0, int p1, const char * p2, int p3) { fk_n = p1; return p1 ? 4 : 0; }
int nq_t9p_cand(int p0, uint16_t * p1, int p2) { return fk_n ? fk_word(p0, p1, p2) : 0; }
int nq_t9p_consumed(int p0) { return fk_n; }
int nq_t9p_exact(int p0) { return 1; }
int nq_t9p_cand_py(int p0, char * p1, int p2) { return 0; }
int nq_t9p_syllables(const char * p0, int p1) { return 0; }
int nq_t9p_syllable(int p0, char * p1, int p2) { return 0; }
int nq_has_result(void) { return fk_rlen > 0; }
void nq_t9_prepare(void) { }
double nq_image_load_time(void) { return 0; }
int nqpy_open(const char * p0) { return 0; }
int nqpy_ready(void) { return 1; }
void nqpy_close(void) { }
int nqpy_syllable_count(void) { return 0; }
void nqpy_set_scheme(int p0) { }
int nqpy_scheme(void) { return 0; }
int nqpy_scheme_count(void) { return 8; }
const char * nqpy_scheme_name(int p0) { return p0 == 0 ? "\xE5\x85\xA8\xE6\x8B\xBC" : "-"; }
int nqpy_scheme_semicolon(int p0) { return 0; }
void nqpy_set_fuzzy(uint32_t p0) { }
uint32_t nqpy_fuzzy(void) { return 0; }
void nqpy_set_bigram(int p0) { }
int nqpy_bigram_pairs(void) { return 0; }
int nqpy_query(const char * p0, int p1) { fk_n = p1; return p1 ? 4 : 0; }
int nqpy_cand(int p0, uint16_t * p1, int p2) { return fk_n ? fk_word(p0, p1, p2) : 0; }
int nqpy_cand_used(int p0) { return fk_n; }
int nqpy_cand_py(int p0, char * p1, int p2) { return fk_ascii(p0 == 0 ? "ni hao" : "ni", p1, p2); }
int nqpy_cand_flags(int p0) { return 4; }
int nqpy_t9_query(const char * p0, int p1, const char * p2, int p3) { fk_n = p1; return p1 ? 4 : 0; }
int nqpy_t9_syllables(const char * p0, int p1) { return 0; }
int nqpy_t9_syllable(int p0, char * p1, int p2) { return 0; }
int nqpy_preedit(char * p0, int p1) { return fk_ascii("ni'hao", p0, p1); }
int nqpy_assoc(const uint16_t * p0, int p1) { return 0; }
int nqpy_assoc_word(int p0, uint16_t * p1, int p2) { return 0; }
int nqpy_user_load(const char * p0) { return 0; }
int nqpy_user_save(void) { return 0; }
int nqpy_user_learn(const char * p0, const uint16_t * p1, int p2) { return 0; }
int nqpy_learn_cand(int p0) { return 0; }
int nqpy_user_forget(const uint16_t * p0, int p1) { return 0; }
int nqpy_pick(int p0) { return 0; }
int nqpy_pick_word(const uint16_t * p0, int p1) { return -1; }
int nqpy_pick_count(void) { return 0; }
int nqpy_user_count(void) { return 0; }
void nqpy_user_clear(void) { }
int nqpy_manual_add(const uint16_t * p0, int p1, const char * p2, const char * p3) { return 0; }
int nqpy_manual_count(void) { return 0; }
int nqpy_manual_get(int p0, uint16_t * p1, int p2, char * p3, int p4, char * p5, int p6) { return 0; }
int nqpy_manual_del(int p0) { return 0; }
int nqpy_word_py(const uint16_t * p0, int p1, char * p2, int p3) { return 0; }
int nqpy_char_pys(const uint16_t * p0, int p1, char * p2, int p3) { return 0; }
